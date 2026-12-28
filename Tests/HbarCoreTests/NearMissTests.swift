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
    NearMiss(.display, #"\langle x \rangel^2"#),
    NearMiss(.display, #"a \vee b, \ve, c"#),
    NearMiss(.display, #"\alpha + \betaa"#),
    // substitutes: only with their brace argument; one right answer, so what follows starts after it
    NearMiss(.display, #"\ket\psi"#),
    NearMiss(.display, #"\bra\phi"#),
    NearMiss(.display, #"\bm{v} = \alpah"#),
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
]

@Test(arguments: nearMisses) func repairNearMisses(_ miss: NearMiss) async throws {
    let eq = Equation(source: miss.source, mode: miss.mode)
    let error = try #require(#expect(throws: TeXError.self) { try render(eq) })
    let proposals = try await Repair.propose(for: eq, error: error, options: CompileOptions(), model: false)
    #expect(proposals.map(\.equation.source) == miss.rules)
}
