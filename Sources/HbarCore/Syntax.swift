import Foundation

/// LaTeX source helpers for front ends (the app's editors, a future terminal UI).
public enum LaTeXSyntax {
    public enum Kind: Sendable { case bracket, math, number, command, environment, comment }

    /// Coloured ranges in UTF-16 offsets (NSString, NSTextStorage). Later entries win where
    /// they overlap, so a comment repaints everything inside it.
    public static func tokens(in text: String) -> [(range: NSRange, kind: Kind)] {
        let all = NSRange(location: 0, length: (text as NSString).length)
        return rules.flatMap { rule in
            rule.regex.matches(in: text, range: all).map { (range: $0.range(at: rule.group), kind: rule.kind) }
        }
    }

    // a % after an even run of backslashes starts a comment (\% is a percent sign, \\% a line break then a comment).
    // The environment name excludes `{` too: the editors restyle on every keystroke, on the main
    // thread, and each unclosed \begin{ of a reopened source scanned to the end (56 KB: 2 s)
    private static let rules: [(regex: NSRegularExpression, group: Int, kind: Kind)] = ([
        (#"[{}\[\]]"#, 0, .bracket),
        (#"[$&^_]"#, 0, .math),
        (#"\d+(?:\.\d+)?"#, 0, .number),
        (#"\\(?:[A-Za-z@]+\*?|.)"#, 0, .command),
        (#"\\(?:begin|end)\{([^{}]*)\}"#, 1, .environment),
        (#"(?:^|[^\\])(?:\\\\)*(%.*)"#, 1, .comment),
    ] as [(String, Int, Kind)]).map { (try! NSRegularExpression(pattern: $0.0, options: .anchorsMatchLines), $0.1, $0.2) }

    /// ⌘/ in code editors, on whole lines: prefix each non-blank line with "% ", or, if every
    /// non-blank line is already commented, remove the first "%" (and one space after it).
    public static func toggleComment(_ lines: String) -> String {
        var parts = lines.components(separatedBy: "\n")
        let isBlank = { (l: String) in l.allSatisfy(\.isWhitespace) }
        let commented = parts.filter { !isBlank($0) }
            .allSatisfy { $0.drop(while: \.isWhitespace).hasPrefix("%") }
        for (i, line) in parts.enumerated() where !isBlank(line) {
            if !commented { parts[i] = "% " + line; continue }
            let p = line.firstIndex(of: "%")!
            var rest = line[line.index(after: p)...]
            if rest.first == " " { rest = rest.dropFirst() }
            parts[i] = String(line[..<p] + rest)
        }
        return parts.joined(separator: "\n")
    }
}
