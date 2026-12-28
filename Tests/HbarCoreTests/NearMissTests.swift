@testable import HbarCore
import Testing

/// What the repair rules alone give (no model, so the same on every Mac and in CI) for inputs a
/// rule must not turn into a wrong answer that compiles, and for every input a review found a rule
/// mishandling. A new rule or a new order in `propose` runs against all of them; a new finding
/// adds a line. Empty: no rule answers, the model's turn.
struct NearMiss: Sendable, CustomTestStringConvertible {
    let mode: Mode, source: String, rules: [String]
    init(_ mode: Mode, _ source: String, _ rules: [String] = []) { (self.mode, self.source, self.rules) = (mode, source, rules) }
    var testDescription: String { "[\(mode)] \(source)" }
}

let nearMisses: [NearMiss] = [
    // names that are no typo of a known command: one edit makes another that compiles
    NearMiss(.display, #"\sgn(x)"#),
    NearMiss(.display, #"\RR^n"#),
    NearMiss(.display, #"\dv{f}{x}"#),
    NearMiss(.display, #"\e^{i\pi} = -1"#),
    NearMiss(.display, #"\ce{H2O}"#),
    NearMiss(.display, #"\si{m}"#),
    NearMiss(.display, #"\mathbbm{1}"#),
    // a misspelt command of 4+ letters: the nearest known one (real formulas, 27 Dec: the model
    // gave \mathbb{P} for \mahcal{P}, \norm{\vb{\Gamma}} for \vb{\Gamm})
    NearMiss(.display, #"\langle x \rangel^2"#, [#"\langle x \rangle^2"#]),
    NearMiss(.display, #"\mahcal{P}"#, [#"\mathcal{P}"#]),
    NearMiss(.display, #"\Simga^2 + \Simga"#, [#"\Sigma^2 + \Sigma"#]),
    NearMiss(.display, #"\mega t"#, [#"\omega t"#]),
    // two as close: the one used most (\qquad 16, \quad 2)
    NearMiss(.display, #"a \quqad b"#, [#"a \qquad b"#]),
    // two misspelt: one per rule round
    NearMiss(.display, #"\theat_1 + \alpah"#, [#"\theta_1 + \alpha"#]),
    // under 4 letters, a known name plus letters (glued), a tie: the model's turn
    NearMiss(.display, #"\pha + 1"#),
    NearMiss(.display, #"p \impliess q"#),
    NearMiss(.display, #"\bigcip_i A_i"#),
    // real names of packages not loaded (review of c7304f9): a negation or a prefix letter makes
    // a name of its own, a candidate under 4 letters, a letter's case
    NearMiss(.display, #"a \nequiv b"#),
    NearMiss(.display, #"A \nsubset B"#),
    NearMiss(.display, #"\diff x"#),
    NearMiss(.display, #"\sign(x)"#),
    NearMiss(.display, #"\Alpha + 1"#),
    // known: real names of packages not listed in Commands, renamed to one that compiles
    NearMiss(.display, #"\arccot x"#, [#"\arccos x"#]),
    // unicode-math's names are no typos (\bigtimes is not \bigotimes, \precneq not \preceq)
    NearMiss(.display, #"\bigtimes_i A_i"#),
    NearMiss(.display, #"x \precneq y"#),
    NearMiss(.display, #"a \Nearrow b"#),
    // a doubled first letter is a typo, not a name of its own
    NearMiss(.display, #"a \ccdot b"#, [#"a \cdot b"#]),
    NearMiss(.display, #"a \vee b, \ve, c"#),
    NearMiss(.display, #"\alpha + \betaa"#),
    // substitutes: only with their brace argument; one right answer, so what follows starts after it
    NearMiss(.display, #"\ket\psi"#),
    NearMiss(.display, #"\bra\phi"#),
    NearMiss(.display, #"\bm{v} = \alpah"#, [#"\boldsymbol{v} = \alpha"#]),
    NearMiss(.display, #"\bm{v} + a_i_j"#, [#"\boldsymbol{v} + a_{i_j}"#, #"\boldsymbol{v} + a_{ij}"#]),
    // known limit: physics meant ⟨a|b⟩
    NearMiss(.display, #"\bra{a}\ket{b}"#, [#"\langle a||b\rangle"#]),
    // & # _ in prose: escaped, except where they are TeX's
    NearMiss(.text, ##"Sample #2 of run_02 & co."##, [##"Sample \#2 of run\_02 \& co."##]),
    NearMiss(.text, #"R&D: \begin{tabular}{cc} a & b \end{tabular}"#, [#"R\&D: \begin{tabular}{cc} a & b \end{tabular}"#]),
    NearMiss(.text, #"\begin {tabular}{cc} a & b \end {tabular} R&D"#, [#"\begin {tabular}{cc} a & b \end {tabular} R\&D"#]),
    NearMiss(.text, #"R&D grew: \begin{align*} a &= b \\ c &= d \end{align*}"#, [#"R\&D grew: \begin{align*} a &= b \\ c &= d \end{align*}"#]),
    NearMiss(.text, #"See \ref{sec_intro} for R&D."#, [#"See \ref{sec_intro} for R\&D."#]),
    NearMiss(.text, #"\verb*|a b| R&D"#, [#"\verb*|a b| R\&D"#]),
    NearMiss(.text, "R&D % costs in $ here\nand Q&A", ["R\\&D % costs in $ here\nand Q\\&A"]),
    NearMiss(.text, #"where a_ij are the entries & more"#),
    // a reference command the preamble does not define is removed (nothing to refer to)
    NearMiss(.text, #"\parencite{smith_2020} on R&D"#, [#" on R\&D"#]),
    // \url becomes \texttt, its characters printed
    NearMiss(.text, #"See \url{https://ex.org/~me/a_b} now."#, [#"See \texttt{https://ex.org/\textasciitilde{}me/a\_b} now."#]),
    NearMiss(.text, #"See \url{a\_b} now."#, [#"See \texttt{a\_b} now."#]),
    // a \right with no \left: paired with the opener the delimiter asks for (the nearest one left
    // open in its group, else the group's start), then the \right removed
    NearMiss(.display, #"\alpha + \beta\mu\nu\right)"#, [#"\left( \alpha + \beta\mu\nu\right)"#, #"\alpha + \beta\mu\nu)"#]),
    NearMiss(.display, #"f(x + y \right)"#, [#"f\left(x + y \right)"#, #"f(x + y )"#]),
    NearMiss(.display, #"(a)(b \right)"#, [#"(a)\left(b \right)"#, #"(a)(b )"#]),
    NearMiss(.display, #"(a) + b \right)"#, [#"\left( (a) + b \right)"#, #"(a) + b )"#]),
    NearMiss(.display, #"\Big| \frac{x}{y} \right|"#, [#"\left| \frac{x}{y} \right|"#, #"\Big| \frac{x}{y} |"#]),
    NearMiss(.display, #"\frac{a}{b \right]}"#, [#"\frac{a}{\left[ b \right]}"#, #"\frac{a}{b ]}"#]),
    NearMiss(.display, #"\sqrt{x \right) + y} + z"#, [#"\sqrt{\left( x \right) + y} + z"#, #"\sqrt{x ) + y} + z"#]),
    // a brace left open is no stray \right: the model's turn
    NearMiss(.display, #"{a + b"#),
    NearMiss(.display, #"\langle a, b \right\rangle"#, [#"\left\langle a, b \right\rangle"#, #"\langle a, b \rangle"#]),
    NearMiss(.display, #"\left( a \right) + b \right)"#, [#"\left( \left( a \right) + b \right)"#, #"\left( a \right) + b )"#]),
    NearMiss(.display, "% (\na \\right)", ["\\left( % (\na \\right)", "% (\na )"]),
    NearMiss(.display, #"a \right."#, [#"\left. a \right."#, #"a "#]),
    // with a relation before it in its group, where the \left went is a guess (real formulas: wrong
    // 3 of 3): the removal only, after the model's answer. One in a subscript is not at its level
    NearMiss(.display, #"c = a + b \right)"#, [#"c = a + b )"#]),
    NearMiss(.display, #"H = -t\sum_{\langle ij \rangle} c^\dagger_i c_j + \text{h.c.}\right) + U"#,
             [#"H = -t\sum_{\langle ij \rangle} c^\dagger_i c_j + \text{h.c.}) + U"#]),
    NearMiss(.display, #"a \le b \right)"#, [#"a \le b )"#]),
    NearMiss(.align, #"a &= b + c \right)"#, [#"a &= b + c )"#]),
    NearMiss(.display, #"\sqrt{x = y \right)}"#, [#"\sqrt{x = y )}"#]),
    NearMiss(.display, #"\sum_{n=1}^{N} c_n \right)"#, [#"\left( \sum_{n=1}^{N} c_n \right)"#, #"\sum_{n=1}^{N} c_n )"#]),
    NearMiss(.display, #"a = \frac{b}{c \right)}"#, [#"a = \frac{b}{\left( c \right)}"#, #"a = \frac{b}{c )}"#]),
    // an opener spelt by name is that opener: \left goes before it, no second one at the start
    NearMiss(.display, #"\lvert x \right|"#, [#"\left\lvert x \right|"#, #"\lvert x |"#]),
    NearMiss(.display, #"\vert x \right|"#, [#"\left\vert x \right|"#, #"\vert x |"#]),
    NearMiss(.display, #"\lbrack 0, 1 \right]"#, [#"\left\lbrack 0, 1 \right]"#, #"\lbrack 0, 1 ]"#]),
    NearMiss(.display, #"\lbrace a, b \right\}"#, [#"\left\lbrace a, b \right\}"#, #"\lbrace a, b \}"#]),
    NearMiss(.display, #"\lVert v \right\|"#, [#"\left\lVert v \right\|"#, #"\lVert v \|"#]),
    // two bars or more before it: which one opens is a guess, the removal only
    NearMiss(.display, #"|x + |y| \right|"#, [#"|x + |y| |"#]),
    // known limit: a closed pair counts too, so the pairing is lost here
    NearMiss(.display, #"|x| + |y \right|"#, [#"|x| + |y |"#]),
    // "Extra }": the first } that closes nothing, removed (after the model's answer). Escaped
    // braces and comments are no braces
    NearMiss(.display, #"\frac{a}{b}} + c"#, [#"\frac{a}{b} + c"#]),
    NearMiss(.display, #"f\} } + 1"#, [#"f\}  + 1"#]),
    NearMiss(.display, "a = b % {\n} + c", ["a = b % {\n + c"]),
    // \bgroup opens like {: the } that closes nothing is the last one
    NearMiss(.display, #"\bgroup a+b }^2 }"#, [#"\bgroup a+b }^2 "#]),
    NearMiss(.display, #"\bgroup a \egroup } + b"#, [#"\bgroup a \egroup  + b"#]),
    // known limit: a dropped { gives the same message, and the removal changes the formula
    // (real formulas, 28 Dec: right on 21 of 21 extra braces, wrong on 9 of 9 dropped {)
    NearMiss(.display, #"x^2+y} = 1"#, [#"x^2+y = 1"#]),
    // "Extra }, or forgotten \right.": a } inside the pair closes nothing; one closing a { with a
    // \left open balances, nothing to remove
    NearMiss(.display, #"\left( a } b \right)"#, [#"\left( a  b \right)"#]),
    NearMiss(.display, #"\sqrt{\left( x } + y"#),
    // known limit: in align the } closes the aligned group, and TeX says something else
    // (Undefined control sequence at \end{aligned})
    NearMiss(.align, #"a &= b } + c"#),
]

@Test(arguments: nearMisses) func repairNearMisses(_ miss: NearMiss) async throws {
    let eq = Equation(source: miss.source, mode: miss.mode)
    let error = try #require(#expect(throws: TeXError.self) { try render(eq) })
    let proposals = try await Repair.propose(for: eq, error: error, options: CompileOptions(), model: false)
    #expect(proposals.map(\.equation.source) == miss.rules)
}
