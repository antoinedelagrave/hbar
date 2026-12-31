@testable import HbarCore
import Foundation
import Testing

/// Every scan of untrusted text in HbarCore stays linear, the class five review rounds found one
/// scan at a time: each entry point below, on each hostile shape. A call over 2 s at 2,000
/// characters or 5 s at 8,000 fails; one slower than 20 ms at 8,000 is timed again at 32,000:
/// linear costs x4, quadratic x16, cubic x64.
/// A new scan of untrusted text gets an entry here; a new shape, a line in `pieces`. An entry
/// whose scans sit behind a structural check wraps the input so it passes (the align frame, a
/// PDF stamp accepts): a bare run returned before the scan and hid a quadratic one.
@Test func untrustedScansAreLinear() {
    let entries: [(String, (String) -> Void)] = [
        ("ruleFix environment", { _ = Repair.ruleFix($0, mode: .display, error: "! LaTeX Error: Bad math environment delimiter.") }),
        ("ruleFix numbering", { _ = Repair.ruleFix($0, mode: .display, error: "! Package amsmath Error: \\tag not allowed here.") }),
        ("ruleFix superscript", { _ = Repair.ruleFix($0, mode: .display, error: "! Double superscript.") }),
        ("ruleFix reference", { _ = Repair.ruleFix($0, mode: .display, error: "! Undefined control sequence.\nl.1 \\cref") }),
        ("ruleFix text", { _ = Repair.ruleFix($0, mode: .text, error: "! Missing $ inserted.") }),
        ("ruleFix substitute", { _ = Repair.ruleFix($0, mode: .display, error: "! Undefined control sequence.\nl.1 \\ket") }),
        ("ruleFix url", { _ = Repair.ruleFix($0, mode: .text, error: "! Undefined control sequence.\nl.1 \\url") }),
        ("ruleFix specials", { _ = Repair.ruleFix($0, mode: .display, error: "! Misplaced alignment tab character &.") }),
        ("ruleFix specials text", { _ = Repair.ruleFix($0, mode: .text, error: "! Misplaced alignment tab character &.") }),
        ("readings subscript", { _ = Repair.readingCandidates($0, error: "! Double subscript.") }),
        ("readings glued", { _ = Repair.readingCandidates($0, error: "! Undefined control sequence.\nl.1 \\betaa") }),
        ("undefinedCommand", { _ = Repair.undefinedCommand(in: "l.1 " + $0) }),
        ("removingReferences", { _ = Repair.removingReferences($0, keys: ["a"]) }),
        ("packages", { _ = Repair.packages(in: $0) }),
        ("clean", { _ = Repair.clean($0) }),
        ("pairingStrayRight", { _ = Repair.pairingStrayRight($0 + #"\right)"#) }),
        ("withoutExtraBrace", { _ = Repair.withoutExtraBrace($0 + "}") }),
        ("withoutExtraBrace bgroup", { _ = Repair.withoutExtraBrace($0.replacing("{", with: #"\bgroup "#).replacing("}", with: #"\egroup "#) + "}") }),
        ("inventsNothing", { _ = Repair.inventsNothing($0, from: $0 + "x") }),
        ("nearestCommand preamble", { _ = Repair.nearestCommand(to: #"\expvl"#, preamble: $0) }),
        ("nearestCommand name", { _ = Repair.nearestCommand(to: "\\" + $0, preamble: "") }),
        ("nearestCommand name loaded", { _ = Repair.nearestCommand(to: "\\" + $0, preamble: "\\usepackage{amsmath,amssymb,physics,mathtools,unicode-math}") }),
        ("answers", { _ = Repair.answers(from: $0) }),
        ("unframed", { _ = Repair.unframed("\\begin{aligned}" + $0 + "\\end{aligned}", mode: .align) }),
        ("changedRange", { _ = Repair.changedRange(from: $0, to: $0 + "x") }),
        ("markedRange written", { _ = Repair.markedRange(from: $0, to: $0 + "x") }),
        ("markedRange renamed", { _ = Repair.markedRange(from: "\\" + $0 + "x", to: "\\" + $0) }),
        ("markedRange cut", { _ = Repair.markedRange(from: $0 + "}" + $0, to: $0 + $0) }),
        ("fixLabel written", { _ = Repair.fixLabel(from: $0, to: "\\" + $0 + "x") }),
        ("fixLabel deleted", { _ = Repair.fixLabel(from: "\\" + $0 + "x", to: "\\" + $0) }),
        ("Explain.reason file", { _ = Explain.reason(for: "! LaTeX Error: File `" + $0, token: $0) }),
        ("Explain.reason unicode", { _ = Explain.reason(for: "! LaTeX Error: Unicode character " + $0, token: nil) }),
        ("Explain.reason undefined", { _ = Explain.reason(for: "! Undefined control sequence.", token: $0, undefined: ($0, $0)) }),
        // reaches the file:line: prefix
        ("Explain.reason bare", { _ = Explain.reason(for: $0, token: $0) }),
        ("undefinedCommand log", { _ = undefinedCommand(inLog: "! Undefined control sequence.\n" + $0) }),
        // release tags come from the network
        ("versionNumbers", { _ = versionNumbers($0) }),
        ("isNewer", { _ = isNewer("v" + $0, than: "0.5.0") }),
        ("tokens", { _ = LaTeXSyntax.tokens(in: $0) }),
        ("toggleComment", { _ = LaTeXSyntax.toggleComment($0) }),
        ("unresolvedReferences", { _ = unresolvedReferences(inLog: $0) }),
        ("errorSummary", { _ = errorSummary($0) }),
        // "b" never follows, so every place the tail fits is tried
        ("stopRange source", { _ = stopRange(inLog: "! x\nl.1 ...aa\n b", before: "", source: $0) }),
        ("stopRange log", { _ = stopRange(inLog: "! x\nl.1 " + $0, before: "", source: "x") }),
        ("stopRange both", { _ = stopRange(inLog: "! x\nl.1 ..." + $0.suffix(150) + "\n b", before: "", source: $0) }),
        // the tail fits at every place of a blank run, and the unread part is blanks too
        ("stopRange blanks", { _ = stopRange(inLog: "! x\nl.1 ..." + String(repeating: " ", count: 70) + "\n b", before: "", source: "x" + String(repeating: " ", count: $0.count) + "y") }),
        ("stopRange opener", { _ = stopRange(inLog: "! Missing } inserted.", before: "", source: $0) }),
        // every place the start of the name followed by a letter, so the search goes on each time
        ("stopRange undefined", { _ = stopRange(inLog: "! Undefined control sequence.\n<argument> \\a\nl.2 ", before: "",
                                                source: (String(repeating: "\\ab", count: $0.count / 3) + $0).filter { !$0.isNewline }) }),
        ("reader", { _ = LaTeXiT.equation(inPDF: Data(("%PDF-1.4\n" + $0).utf8)) }),
        ("stamp", { _ = try? stamp(Data(minimalPDF($0).utf8), scale: 1, tag: "t") }),
        ("png", { _ = png(fromPDF: Data(pagedPDF($0).utf8), of: Equation(source: "x")) }),
    ]
    // the wrapper passes stamp's checks, so the scans behind them run
    #expect((try? stamp(Data(minimalPDF("x").utf8), scale: 1, tag: "t")) != nil)
    // and png's: CGPDF finds the page, so the drawing runs
    #expect(png(fromPDF: Data(pagedPDF("x").utf8), of: Equation(source: "x")) != nil)
    // runs of one piece, then " x" (something that does not match)
    let pieces = [" ", "\t", "\n", "1", "a", "x\u{301}", "\u{301}", "[", "{", "(", "\\", "~", "%", "$", "_", "^", "&", "`",
                  "\\begin{", "\\begin{equation} x ", "\\end{equation}", "\\begin{aligned}", "\\text{", "\\\\",
                  "\\cite", "cite", "\\ref", "\\eqref{", "\\tag", "\\tag{", "\\label{", "\\notag",
                  "\\usepackage", "\\usepackage[", "\\usepackage{", "a_", "a^", "x^{", "a_b_", "x^2^", "\\betaa",
                  "l.1 ", "! ", "a.tex:1: ", "LaTeX Warning: Reference `", "OR\n", "```",
                  "0 obj ", "1 0 obj ", "/Type /Page ", "/MediaBox[", "/Contents[", "trailer<<",
                  "<latexit sha1_base64=\"", "stream\n", "\\ket", "\\ket{", "#", "\\text{a_bc ",
                  "\\verb|a|", "\\verb|", "\\verb*|", "\\ref[a]{b}", "\\ref[", "%\n", "\\begin{tabular}", "\\end{tabular}",
                  "\\begin {", "\\url{a\\_b^", "\\citecite"]
    // and a long run, then many matches; x then combining marks is one long Character
    let runs = [("", " "), ("", "1"), ("", "a"), ("x", "\u{301}")]
    let matches = ["\\notag", "\\ref{a}", "\\tag{1}", "\\cite{a}", " x"]
    // and one long control word (\citecite...cite x)
    let words = ["cite", "ref", "tag", "a"]
    let inputs: [(name: String, make: (Int) -> String)] =
        pieces.map { p in (p.debugDescription, { n in String(repeating: p, count: n / p.count) + " x" }) }
        + runs.flatMap { head, body in matches.map { m in ("\((head + body).debugDescription) run then \(m.debugDescription)", { n in
            "%" + head + String(repeating: body, count: n / 2) + String(repeating: m, count: n / 2 / m.count) }) } }
        + words.map { w in ("\\\(w)\(w)...", { n in "\\" + String(repeating: w, count: n / w.count) + " x" }) }

    func seconds(_ work: () -> Void) -> Double {
        let start = ContinuousClock.now
        work()
        let d = ContinuousClock.now - start
        return Double(d.components.seconds) + Double(d.components.attoseconds) * 1e-18
    }
    func fastest(_ work: () -> Void) -> Double { (0..<3).map { _ in seconds(work) }.min() ?? 0 }
    for input in inputs {
        let (tiny, small) = (input.make(2000), input.make(8000))
        for (entry, work) in entries {
            // a cubic scan would not finish at the larger sizes: over 2 s at 2,000 fails here
            guard seconds({ work(tiny) }) < 2 else {
                Issue.record("\(entry) on \(input.name): over 2 s at 2,000 characters"); continue
            }
            let t = seconds { work(small) }
            guard t > 0.02 else { continue }
            guard t < 5 else { Issue.record("\(entry) on \(input.name): over 5 s at 8,000 characters"); continue }
            // a ratio over 10 is timed again on the fastest of three runs: one run took a busy
            // machine's pause for a quadratic cost
            var ratio = seconds { work(input.make(32000)) } / t
            if ratio >= 10 { ratio = fastest { work(input.make(32000)) } / fastest { work(small) } }
            #expect(ratio < 10, "\(entry) on \(input.name): x\(Int(ratio)) for x4 input")
        }
    }
}

/// A PDF that stamp accepts, with `run` before the page and inside its dictionary.
private func minimalPDF(_ run: String) -> String {
    "%PDF-1.4\n\(run)\n1 0 obj\n<< /Type /Page /Resources 2 0 R /MediaBox [0 0 1 1] \(run) >>\nendobj\n"
        + "2 0 obj\n<< >>\nendobj\ntrailer\n<< /Size 3 >>\nstartxref\n0\n%%EOF\n"
}

/// A PDF whose page CGPDF opens, with `run` as its content stream.
private func pagedPDF(_ run: String) -> String {
    "%PDF-1.4\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n"
        + "3 0 obj\n<< /Type /Page /Parent 2 0 R /Resources << >> /MediaBox [0 0 1 1] /Contents 4 0 R >>\nendobj\n"
        + "4 0 obj\n<< /Length \(run.utf8.count) >>\nstream\n\(run)\nendstream\nendobj\ntrailer\n<< /Size 5 /Root 1 0 R >>\n%%EOF\n"
}
