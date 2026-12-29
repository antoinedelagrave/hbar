import Foundation
@testable import HbarCore
import Testing

/// The error box's sentence for each kind of TeX message real formulas produce (the corpus eval's
/// 139 broken formulas: undefined commands, extra and missing braces, unclosed arguments, Unicode
/// characters cover about 95%), and none for a message it does not know: the box then shows TeX's
/// own line.
@Test(arguments: [
    ("! Extra }, or forgotten $.", "}", "Extra }", "This `}` closes no group."),
    (#"! Extra }, or forgotten \right."#, "}", "Extra }", "This `}` closes no group."),
    ("! Missing } inserted.", "{", "Missing }", "A group opened by `{` is never closed."),
    (#"! File ended while scanning use of \frac."#, #"\frac"#, "Unclosed argument", #"An argument of `\frac` is never closed."#),
    ("! Missing { inserted.", "^", "Missing {", "A group in braces is needed here."),
    ("! LaTeX Error: Unicode character μ (U+03BC)", "μ", "Unicode character", "`μ` cannot be typeset as is: write its command."),
    (#"! Missing \right. inserted."#, #"\left("#, #"Missing \right"#, #"This `\left(` has no `\right`."#),
    (#"! Extra \right."#, #"\right)"#, #"Extra \right"#, #"This `\right)` has no `\left`."#),
    ("! Double superscript.", "^", "Double superscript", "Two superscripts in a row: group one, as in `x^{a^b}`."),
    ("! Double subscript.", "_", "Double subscript", "Two subscripts in a row: group one, as in `x_{a_b}`."),
    ("! Missing $ inserted.", #"\alpha"#, "Math outside math", #"`\alpha` works in math only."#),
    ("! Misplaced alignment tab character &.", "&", "Stray &", #"`&` separates columns of an alignment; for the sign, write `\&`."#),
    ("! LaTeX Error: Environment pmatrx undefined.", #"\begin{pmatrx}"#, "Unknown environment", "`pmatrx` is not defined."),
    ("! LaTeX Error: File `physics2.sty' not found.", nil, "Missing package", "`physics2` is not installed."),
])
func explainsTeXMessages(message: String, token: String?, title: String, body: String) {
    let reason = Explain.reason(for: message, token: token)
    #expect(reason?.title == title)
    #expect(reason?.body == body)
}

@Test func leavesUnknownMessagesToTeX() {
    #expect(Explain.reason(for: "! Something new happened.", token: "x") == nil)
    // no token where the sentence needs one: TeX's line rather than a sentence with a hole
    #expect(Explain.reason(for: "! Missing $ inserted.", token: nil) == nil)
    // no name from TeX: TeX's line rather than a guess from the mark
    #expect(Explain.reason(for: "! Undefined control sequence.", token: #"\sgn"#) == nil)
}

/// TeX names the command it could not find, and the macro whose definition uses it: the sentence
/// names those, not the marked token (`}` after `\norm{x}`).
@Test func explainsUndefinedCommands() {
    let message = "! Undefined control sequence."
    #expect(Explain.reason(for: message, token: #"\mahcal"#, undefined: (#"\mahcal"#, nil))?.title == "Undefined command")
    #expect(Explain.reason(for: message, token: #"\mahcal"#, undefined: (#"\mahcal"#, nil))?.body == #"`\mahcal` is not defined."#)
    #expect(Explain.reason(for: message, token: "}", undefined: (#"\rVrt"#, #"\norm"#))?.body
        == #"`\rVrt` is not defined; the definition of `\norm` uses it."#)
}

/// TeX's message under -file-line-error (the form the arguments field suggests) reads the same.
@Test func explainsFileLineErrors() {
    #expect(Explain.reason(for: "./eq.tex:7: Undefined control sequence.", token: #"\x"#, undefined: (#"\x"#, nil))?.title == "Undefined command")
    #expect(Explain.reason(for: "./eq.tex:7: Extra }, or forgotten $.", token: "}")?.title == "Extra }")
}

/// What TeX marks is often a neighbour of the mistake: the sentence must not blame it. Real
/// renders, so the message, token and name are the ones the box gets; each case with a near miss
/// that reads the other way.
@Test func explainsWhatTeXMarked() throws {
    func reason(_ source: String, defining: String = "", mode: Mode = .display, arguments: String = "") throws -> (title: String, body: String)? {
        let eq = Equation(source: source, preamble: Equation.defaultPreamble + defining + "\n", mode: mode)
        var options = CompileOptions()
        options.extraArguments = arguments
        let e = try #require(#expect(throws: TeXError.self) { try render(eq, options: options) })
        let token = e.sourceRange.map { (source as NSString).substring(with: $0) }
        return Explain.reason(for: e.summary, token: token, undefined: e.undefined)
    }
    // TeX marks the } closing \text, not the ^ that needs math
    let text = try reason(#"\text{x^2}"#)
    #expect(text?.title == "Math outside math")
    #expect(text?.body.contains("`}`") == false)
    // a blank line ends the math: nothing in the source works in math only
    #expect(try reason("a\n\nb") == nil)
    #expect(try reason("a\n\nb", mode: .inline) == nil)

    // the undefined command is in the definition of the marked one, whatever defines it
    let typo = #"`\operatornme` is not defined; the definition of `\sgn` uses it."#
    #expect(try reason(#"\sgn x"#, defining: #"\newcommand{\sgn}{\operatornme{sgn}}"#)?.body == typo)
    #expect(try reason(#"\sgn x"#, defining: #"\newcommand{\sgn}{\operatornme{sgn}}"#, arguments: "-file-line-error")?.body == typo)
    #expect(try reason(#"\sgn x"#, defining: #"\DeclareRobustCommand{\sgn}{\operatornme{sgn}}"#)?.body == typo)
    #expect(try reason(#"\sgn x"#, defining: #"\NewDocumentCommand{\sgn}{}{\operatornme{sgn}}"#)?.body == typo)
    // or of a macro with arguments, where TeX marks the } closing them
    #expect(try reason(#"\norm{x}"#, defining: #"\newcommand{\norm}[1]{\lVert #1\rVrt}"#)?.body
        == #"`\rVrt` is not defined; the definition of `\norm` uses it."#)
    #expect(try reason(#"\abs{x}"#, defining: #"\usepackage{mathtools}\DeclarePairedDelimiter\abs{\lvert}{\rvrt}"#)?.body
        == #"`\rvrt` is not defined."#)
    // near misses: a definition TeX never reads leaves the marked command undefined
    #expect(try reason(#"\sgn x"#, defining: #"% \newcommand{\sgn}{\operatorname{sgn}}"#)?.body == #"`\sgn` is not defined."#)
    #expect(try reason(#"\sgn x"#, defining: #"\iffalse\newcommand{\sgn}{\operatorname{sgn}}\fi"#)?.body == #"`\sgn` is not defined."#)
    // and one in an argument is the marked one
    #expect(try reason(#"\frac{\alpah}{b}"#)?.body == #"`\alpah` is not defined."#)
}
