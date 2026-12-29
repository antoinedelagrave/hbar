import Foundation

/// A plain sentence for TeX's message, for the error box: a short title naming the kind of
/// mistake and one sentence about the source, commands in `code` spans (Markdown, which SwiftUI
/// sets in monospace). TeX's own text stays the tooltip.
public enum Explain {
    /// nil for a message it does not know, or one whose sentence needs the marked source text
    /// (`token`) when there is none. `undefined`: TeX's name for the command it could not find
    /// and the macro whose definition uses it (`TeXError.undefined`); the token may be a
    /// neighbour, so an undefined command is named from it only.
    public static func reason(for message: String, token: String?, undefined: (name: String, macro: String?)? = nil) -> (title: String, body: String)? {
        let line = message.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? message
        // "! " or, under -file-line-error, "./eq.tex:7: " (Render's isErrorLine)
        let text = line.hasPrefix("! ") ? String(line.dropFirst(2))
            : line.firstMatch(of: /^[^\s:]+:\d+:\s/).map { String(line[$0.range.upperBound...]) } ?? line
        func code(_ s: String) -> String { "`" + s.replacingOccurrences(of: "`", with: "") + "`" }
        func needing(_ title: String, _ body: (String) -> String) -> (title: String, body: String)? {
            token.map { (title, body(code($0))) }
        }

        if text.hasPrefix("Undefined control sequence") {
            guard let undefined else { return nil }
            guard let macro = undefined.macro else { return ("Undefined command", "\(code(undefined.name)) is not defined.") }
            return ("Undefined command", "\(code(undefined.name)) is not defined; the definition of \(code(macro)) uses it.")
        }
        if text.hasPrefix("Extra },") {
            return ("Extra }", "This `}` closes no group.")
        }
        if text.hasPrefix("Missing } inserted") {
            return ("Missing }", "A group opened by `{` is never closed.")
        }
        if let name = after("File ended while scanning use of ", in: text) {
            return ("Unclosed argument", "An argument of \(code(name.trimmingCharacters(in: CharacterSet(charactersIn: ". ")))) is never closed.")
        }
        if text.hasPrefix("Missing { inserted") {
            return ("Missing {", "A group in braces is needed here.")
        }
        if let rest = after("LaTeX Error: Unicode character ", in: text), let char = rest.split(separator: " ").first {
            return ("Unicode character", "\(code(String(char))) cannot be typeset as is: write its command.")
        }
        if text.hasPrefix(#"Missing \right. inserted"#) {
            return needing(#"Missing \right"#) { "This \($0) has no `\\right`." }
        }
        if text.hasPrefix(#"Extra \right"#) {
            return needing(#"Extra \right"#) { "This \($0) has no `\\left`." }
        }
        if text.hasPrefix("Double superscript") {
            return ("Double superscript", "Two superscripts in a row: group one, as in `x^{a^b}`.")
        }
        if text.hasPrefix("Double subscript") {
            return ("Double subscript", "Two subscripts in a row: group one, as in `x_{a_b}`.")
        }
        if text.hasPrefix("Missing $ inserted") {
            // no mark: often a blank line that ended the math, the opposite of this sentence
            guard let token else { return nil }
            // TeX often marks where it noticed (the } closing a \text), not what needs math
            guard token.hasPrefix("\\") || token == "^" || token == "_" else {
                return ("Math outside math", "Something here works in math only.")
            }
            return ("Math outside math", "\(code(token)) works in math only.")
        }
        if text.hasPrefix("Misplaced alignment tab character") {
            return ("Stray &", "`&` separates columns of an alignment; for the sign, write `\\&`.")
        }
        if let rest = after("LaTeX Error: Environment ", in: text), rest.hasSuffix(" undefined.") {
            return ("Unknown environment", "\(code(String(rest.dropLast(" undefined.".count)))) is not defined.")
        }
        if let rest = after("LaTeX Error: File `", in: text), let end = rest.range(of: "' not found") {
            let file = String(rest[..<end.lowerBound])
            return ("Missing package", "\(code(file.hasSuffix(".sty") ? String(file.dropLast(4)) : file)) is not installed.")
        }
        return nil
    }

    private static func after(_ prefix: String, in text: String) -> String? {
        text.hasPrefix(prefix) ? String(text.dropFirst(prefix.count)) : nil
    }
}
