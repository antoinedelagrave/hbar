import Foundation

/// Raw values are LaTeXiT's `latex_mode_t` (LaTeXiTSharedTypes.h, 2.16.6), stored as `type`.
public enum Mode: Int, CaseIterable, Sendable {
    case display = 0, inline = 1, text = 2, align = 4
}

/// An opaque sRGB colour, components in 0...1.
public struct RGB: Codable, Equatable, Sendable {
    public var red, green, blue: Double
    public init(red: Double, green: Double, blue: Double) { (self.red, self.green, self.blue) = (red, green, blue) }
    public static let white = RGB(red: 1, green: 1, blue: 1)
    /// "r g b": PDF operands, and LaTeXiT's colour strings without the alpha.
    var components: String { [red, green, blue].map { String(format: "%.6f", $0) }.joined(separator: " ") }
}

public struct Equation: Equatable, Sendable {
    public var source: String
    /// Everything before `\begin{document}`, `\documentclass` included (LaTeXiT's convention).
    public var preamble: String
    public var mode: Mode
    /// Point size of the output; TeX renders at the class size and `stamp` scales the page.
    public var fontSize: Double
    /// Fills the page behind the equation; nil leaves it transparent. Written to the tag, not
    /// read back: LaTeXiT writes `bkColor` but reads `backgroundColor` (LaTeXProcessor.m:586,
    /// LatexitEquation.m:1162), so its files say white whatever their background.
    public var background: RGB?

    /// Font sizes `render` accepts.
    public static let sizes = 1.0...1000.0

    public init(source: String, preamble: String = Equation.defaultPreamble, mode: Mode = .display, fontSize: Double = 36,
                background: RGB? = nil) {
        self.source = source
        self.preamble = preamble
        self.mode = mode
        self.fontSize = fontSize
        self.background = background
    }

    public static let defaultPreamble = """
        \\documentclass[10pt]{article}
        \\usepackage{amsmath,amssymb}

        """

    /// Object streams off, so `stamp` finds page, resources and trailer in plain text: pdfTeX
    /// `\pdfobjcompresslevel`, LuaTeX `\pdfvariable objcompresslevel`; XeTeX has neither and is
    /// handled by an xdvipdfmx flag (CompileOptions). On the first line, so preamble line
    /// numbers do not shift.
    static let objectStreamsOff = #"\ifdefined\pdfvariable\pdfvariable objcompresslevel=0 \else\ifdefined\pdfobjcompresslevel\pdfobjcompresslevel=0 \fi\fi "#

    /// preview's tightpage crops to the ink box whatever class the preamble loads, so a
    /// LaTeXiT preamble (article) works unchanged. The `%` newline ends a trailing comment.
    /// `fonts` (CompileOptions.fontPreamble) goes after the user's preamble, so it wins.
    func document(fonts: String = "") -> String {
        let (before, after) = wrapping(fonts: fonts)
        return before + source + after
    }

    /// The document around the source: TeX compiles `before + source + after`.
    func wrapping(fonts: String = "") -> (before: String, after: String) {
        let (open, close) = switch mode {
        case .display: ("$\\displaystyle ", "%\n$")
        case .inline: ("$", "%\n$")
        case .text: ("", "%\n")
        // aligned, not align*: align* is \linewidth wide, aligned has its natural width
        case .align: ("$\\displaystyle\\begin{aligned}", "%\n\\end{aligned}$")
        }
        return (Self.objectStreamsOff + preamble + "\n" + fonts + """
            \\usepackage[active,tightpage]{preview}
            \\setlength\\PreviewBorder{1pt}
            \\begin{document}
            \\begin{preview}\(open)
            """, close + "\\end{preview}\n\\end{document}\n")
    }
    var document: String { document() }
}
