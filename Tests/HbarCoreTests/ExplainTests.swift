import Foundation
@testable import HbarCore
import Testing

/// The error box's sentence for each kind of TeX message real formulas produce (the corpus eval's
/// 139 broken formulas: undefined commands, extra and missing braces, unclosed arguments, Unicode
/// characters cover about 95%), and none for a message it does not know: the box then shows TeX's
/// own line.
@Test(arguments: [
    (#"! Undefined control sequence."#, #"\mahcal"#, "Undefined command", #"`\mahcal` is not defined."#),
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
    #expect(Explain.reason(for: "! Undefined control sequence.", token: nil) == nil)
}

/// TeX's message under -file-line-error (the form the arguments field suggests) reads the same.
@Test func explainsFileLineErrors() {
    #expect(Explain.reason(for: "./eq.tex:7: Undefined control sequence.", token: #"\x"#)?.title == "Undefined command")
    #expect(Explain.reason(for: "./eq.tex:7: Extra }, or forgotten $.", token: "}")?.title == "Extra }")
}

/// What TeX marks is often a neighbour of the mistake: the sentence must not blame it. Real
/// renders, so the token is the one the box gets.
@Test func explainsWhatTeXMarked() throws {
    func reason(_ source: String, preamble: String = Equation.defaultPreamble) throws -> (title: String, body: String)? {
        let eq = Equation(source: source, preamble: preamble)
        let e = try #require(#expect(throws: TeXError.self) { try render(eq) })
        let token = e.sourceRange.map { (source as NSString).substring(with: $0) }
        return Explain.reason(for: e.summary, token: token, preamble: preamble)
    }
    // TeX marks the } closing \text, not the ^ that needs math
    let text = try reason(#"\text{x^2}"#)
    #expect(text?.title == "Math outside math")
    #expect(text?.body.contains("`}`") == false)
    // \sgn is defined: the undefined command is in its definition
    let pre = Equation.defaultPreamble + #"\newcommand{\sgn}{\operatornme{sgn}}"# + "\n"
    let sgn = try reason(#"\sgn x"#, preamble: pre)
    #expect(sgn?.body.contains(#"`\sgn` is not defined"#) == false)
    #expect(sgn?.body.contains(#"`\sgn`"#) == true)
}
