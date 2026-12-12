import Foundation

public enum Engine: String, CaseIterable, Codable, Sendable {
    case pdflatex, lualatex, xelatex
}

/// How to run TeX. Everything here is user-editable, so `arguments()` is the trust check.
public struct CompileOptions: Codable, Equatable, Sendable {
    public var engine = Engine.pdflatex
    /// Directory holding the engine binaries (MacTeX: /Library/TeX/texbin).
    public var texBin = "/Library/TeX/texbin"
    /// Extra command-line options, shell-like words (quotes allowed), placed before ours. Values
    /// as -option=value: a bare word would reach TeX as an input file.
    public var extraArguments = ""
    public var timeout = 10.0
    /// Main text font, by family name; "" leaves it to the preamble. Needs fontspec.
    public var textFont = ""
    /// Math font: a family name, or an .otf file name (TeX Live fonts are found by file in
    /// both engines); "" leaves it to the preamble. Must have an OpenType MATH table.
    public var mathFont = ""
    /// UI state: math font picked separately, or matched to the text font.
    public var separateMathFont = false

    public init() {}

    // missing keys take the defaults: settings saved by an older version still load
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = CompileOptions()
        engine = try c.decodeIfPresent(Engine.self, forKey: .engine) ?? d.engine
        texBin = try c.decodeIfPresent(String.self, forKey: .texBin) ?? d.texBin
        extraArguments = try c.decodeIfPresent(String.self, forKey: .extraArguments) ?? d.extraArguments
        timeout = try c.decodeIfPresent(Double.self, forKey: .timeout) ?? d.timeout
        textFont = try c.decodeIfPresent(String.self, forKey: .textFont) ?? d.textFont
        mathFont = try c.decodeIfPresent(String.self, forKey: .mathFont) ?? d.mathFont
        separateMathFont = try c.decodeIfPresent(Bool.self, forKey: .separateMathFont) ?? d.separateMathFont
    }

    /// Preamble lines for the chosen fonts, added after the user's preamble.
    public func fontPreamble() throws -> String {
        guard !textFont.isEmpty || !mathFont.isEmpty else { return "" }
        guard engine != .pdflatex else {
            throw TeXError(summary: "fonts by name need lualatex or xelatex (pdflatex takes font packages in the preamble)", log: "")
        }
        // names land inside \setmainfont{...}: TeX specials would break out of the argument
        for name in [textFont, mathFont] where name.contains(where: { "\\{}%#$^&~\n\r".contains($0) }) {
            throw TeXError(summary: "font name \"\(name)\" contains TeX special characters", log: "")
        }
        var lines = ["\\usepackage{fontspec}"]
        if !textFont.isEmpty { lines.append("\\setmainfont{\(textFont)}") }
        if !mathFont.isEmpty { lines += ["\\usepackage{unicode-math}", "\\setmathfont{\(mathFont)}"] }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The math family that goes with a text family: the longest math family whose name, minus
    /// "Math", is the text family's first word(s). Libertinus Serif -> Libertinus Math,
    /// STIX Two Text -> STIX Two Math (not STIX Math), Fira Sans -> Fira Math.
    public static func mathPartner(of text: String, among math: [String]) -> String? {
        func stem(_ m: String) -> String? {
            for suffix in [" Math", "-Math"] where m.hasSuffix(suffix) { return String(m.dropLast(suffix.count)) }
            return nil
        }
        return math.compactMap { m in stem(m).map { (m, $0) } }
            .filter { _, s in s.count >= 3 && (text == s || text.hasPrefix(s + " ")) }
            .max { $0.1.count < $1.1.count }?.0
    }

    /// Option names we refuse, without leading dashes. Shell escape: re-editing compiles other
    /// people's preambles. The rest break how we find the output (eq.pdf, eq.log in our temp
    /// dir) or the plain-text PDF `stamp` needs (output-driver).
    static let refused = ["shell-escape", "shell-restricted", "enable-write18", "output-directory",
                          "aux-directory", "jobname", "output-format", "output-driver", "ini", "draftmode"]

    /// The full argument list, or a TeXError saying which extra option is refused and why.
    public func arguments() throws -> [String] {
        let extra = try Self.words(extraArguments)
        for word in extra {
            guard word.hasPrefix("-") else {
                throw TeXError(summary: "extra arguments: \"\(word)\" is not an option; give values as -option=value", log: "")
            }
            // TeX takes any unambiguous prefix of an option name (-output-dir, -shell-esc)
            let name = String(word.drop(while: { $0 == "-" }).prefix(while: { $0 != "=" }))
            if Self.refused.contains(where: { $0.hasPrefix(name) }) {
                throw TeXError(summary: "extra arguments: \(word) is not allowed (security or output location)", log: "")
            }
            // a texmf.cnf line beats the environment; openout_any=a would let a reopened preamble
            // write into ~/Library/texlive (writable for luaotfload), which every TeX run searches first.
            // cnf syntax: "name[.program] [=] value"
            let value = word.drop(while: { $0 != "=" }).dropFirst().drop(while: \.isWhitespace)
            if "cnf-line".hasPrefix(name), value.prefix(while: { !" \t=.".contains($0) }) == "openout_any" {
                throw TeXError(summary: "extra arguments: \(word) is not allowed (TeX could write outside its folder)", log: "")
            }
        }
        // ours last: for these flags the last occurrence wins
        var ours = ["-interaction=nonstopmode", "-halt-on-error", "-no-shell-escape"]
        // xdvipdfmx ignores \pdfobjcompresslevel; 0x0040 = "Do not use object stream" (xdvipdfmx --help)
        if engine == .xelatex { ours.append("-output-driver=xdvipdfmx -C 0x0040") }
        return extra + ours + ["eq.tex"]
    }

    /// Splits like a shell, minus expansion: whitespace separates, '...' and "..." group.
    static func words(_ s: String) throws -> [String] {
        var words: [String] = [], current = "", quote: Character?, inWord = false
        for c in s {
            if let q = quote {
                if c == q { quote = nil } else { current.append(c) }
            } else if c == "\"" || c == "'" {
                quote = c; inWord = true
            } else if c.isWhitespace {
                if inWord { words.append(current); current = ""; inWord = false }
            } else {
                current.append(c); inWord = true
            }
        }
        if quote != nil { throw TeXError(summary: "extra arguments: unclosed quote", log: "") }
        if inWord { words.append(current) }
        return words
    }
}
