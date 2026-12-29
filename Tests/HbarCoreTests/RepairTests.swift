import Foundation
@testable import HbarCore
import Testing

/// The model must see the author's text, not the template TeX quotes back with its line numbers:
/// given the template, it copied `\begin{preview}$\displaystyle` into an answer.
@Test(arguments: [Mode.display, .inline]) func repairPromptHidesTheTemplate(mode: Mode) throws {
    let eq = Equation(source: #"\alpha + \betaa"#, mode: mode)
    let e = #expect(throws: TeXError.self) { try render(eq) }
    let prompt = Repair.prompt(source: eq.source, error: try #require(e).summary, packages: ["amsmath"])
    #expect(prompt.contains(#"near: \alpha + \betaa"#))
    #expect(!prompt.contains("preview") && !prompt.contains("displaystyle") && prompt.firstMatch(of: /l\.\d/) == nil)
    // cut on the left, at the end, and the line numbers inside messages
    #expect(Repair.clean("! Double superscript.\nl.7 ...review}$\\displaystyle x_i^2^") == "! Double superscript.\nnear: x_i^2^")
    // cut between } and $: the template did reach the model
    #expect(Repair.clean("! Extra \\right.\nl.7 ...$\\displaystyle \\alpha + \\beta \\right)") == "! Extra \\right.\nnear: \\alpha + \\beta \\right)")
    // a $\displaystyle the person wrote (text mode) is not the template's
    #expect(Repair.clean("! X\nl.7 ...ay the words here and $\\displaystyle x \\foo").contains("words here"))
    #expect(Repair.clean("! Missing $ inserted.\nl.8 $\\end{preview}") == "! Missing $ inserted.\nat the end of the formula")
    #expect(Repair.clean("! LaTeX Error: \\begin{cases} on input line 7 ended by \\end{case}.") == "! LaTeX Error: \\begin{cases} ended by \\end{case}.")
    #expect(Repair.answer(from: "```latex\nAnswer: $$E = mc^2$$\n```") == "E = mc^2")
    // two readings, split at a line OR; a duplicate and a third are dropped
    #expect(Repair.answers(from: "a_{i_j}\nOR\na_{ij}\nor\na_{ij}") == ["a_{i_j}", "a_{ij}"])
    #expect(Repair.answers(from: "\\begin{matrix} 1 \\\\\n 2 \\end{matrix}") == ["\\begin{matrix} 1 \\\\\n 2 \\end{matrix}"])
}

/// Which commands are right depends on the preamble (\ket under physics): the model is told
/// what it loads, not a fixed list. Comments load nothing.
@Test func repairSeesThePreamblesPackages() {
    let preamble = #"""
        \documentclass[10pt]{article}
        \usepackage{amsmath,amssymb}
        \usepackage[arrowdel]{physics} % kets
        % \usepackage{braket}
        \usepackage { siunitx }\usepackage{amsmath}
        """#
    #expect(Repair.packages(in: preamble) == ["amsmath", "amssymb", "physics", "siunitx"])
    #expect(Repair.prompt(source: "x", error: "!", packages: []).contains("Packages: none"))
}

/// The rules' repair, shown in the error box before anyone asks, carries the PDF of the check
/// that it compiles: the box shows the repaired formula typeset without another TeX run.
@Test func ruleRepairKeepsItsRender() async throws {
    let eq = Equation(source: #"\hbar + \betta"#, preamble: Equation.defaultPreamble, mode: .display)
    let e = try #require(#expect(throws: TeXError.self) { try render(eq) })
    let fix = try #require(try await Repair.ruleRepair(for: eq, error: e))
    #expect(fix.equation.source == #"\hbar + \beta"#)
    let pdf = try #require(fix.pdf)
    #expect(pdf.starts(with: Data("%PDF".utf8)))
}

/// TeX says the undefined command is in a macro's definition: the mistake is in the preamble,
/// and the rules, which read the macro's name off TeX's line, would rename the macro
/// (\arccot -> \arccos compiles) or replace it (\R -> \mathbb{R} for a \mathscr R). No rule
/// answers; a command undefined in the source still gets its fix.
@Test func rulesLeaveADefinitionAlone() async throws {
    func rules(_ source: String, defining: String) async throws -> [String] {
        let eq = Equation(source: source, preamble: Equation.defaultPreamble + defining + "\n")
        let e = try #require(#expect(throws: TeXError.self) { try render(eq) })
        return try await Repair.propose(for: eq, error: e, options: CompileOptions(), model: false).map(\.equation.source)
    }
    #expect(try await rules(#"\arccot x"#, defining: #"\DeclareRobustCommand{\arccot}{\operatornme{arccot}}"#) == [])
    #expect(try await rules(#"\arccot x"#, defining: #"\NewDocumentCommand{\arccot}{}{\operatornme{arccot}}"#) == [])
    #expect(try await rules(#"\arccot x"#, defining: #"\gdef\arccot{\operatornme{arccot}}"#) == [])
    #expect(try await rules(#"\R"#, defining: #"\newcommand{\R}{\mathscr{R}}"#) == [])
    // near miss: undefined in the source, the macro unrelated
    #expect(try await rules(#"\arccot x + \betta"#, defining: #"\DeclareRobustCommand{\arccot}{\operatorname{arccot}}"#) == [#"\arccot x + \beta"#])
}

/// What has one right answer is fixed by rule, never by the model: pasted environments,
/// numbering, references, delimiters. Real TeX errors, so the rules see what TeX says.
@Test func rulesFixWhatHasOneAnswer() async throws {
    func proposals(_ source: String, _ mode: Mode = .display, preamble: String = Equation.defaultPreamble) async throws -> [Repair.Proposal] {
        let eq = Equation(source: source, preamble: preamble, mode: mode)
        let e = try #require(#expect(throws: TeXError.self) { try render(eq) })
        return try await Repair.propose(for: eq, error: e)
    }
    func fixed(_ p: [Repair.Proposal]) -> [String] { p.map { $0.equation.source.replacing(/\s+/, with: " ") } }
    // the case from a paper: align with a label, pasted into align mode
    #expect(fixed(try await proposals(#"\begin{align} a &= b \label{eq:one} \\ c &= d \end{align}"#, .align)) == [#"a &= b \\ c &= d"#])
    #expect(fixed(try await proposals(#"\begin{align*} a &= b \\ c &= d \end{align*}"#)) == [#"\begin{aligned} a &= b \\ c &= d \end{aligned}"#])
    #expect(fixed(try await proposals(#"a + b = c \label{eq:sum} \tag{3.1}"#)) == ["a + b = c"])
    #expect(fixed(try await proposals(#"x \cref{eq:a}"#)) == ["x"])
    #expect(fixed(try await proposals(#"\[ E = mc^2 \]"#)) == ["E = mc^2"])
    #expect(fixed(try await proposals(#"\sum_{i=1}^{n} x_i^2^3"#)) == [#"\sum_{i=1}^{n} {x_i^2}^3"#])
    // two readings, both kept, by rule
    #expect(fixed(try await proposals("a_i_j")) == ["a_{i_j}", "a_{ij}"])
    #expect(try await proposals("a_i_j").allSatisfy { !$0.byModel })
}

/// Unwrapping (pasted delimiters, a pasted environment) has one answer, so the readings and the
/// model go on from the unwrapped source; a rule that guesses (\tag removal) hands nothing on.
@Test func unwrapsHandOnGuessesDoNot() async throws {
    func proposals(_ source: String) async throws -> [Repair.Proposal] {
        let eq = Equation(source: source)
        return try await Repair.propose(for: eq, error: try #require(#expect(throws: TeXError.self) { try render(eq) }))
    }
    let unwrapped = try await proposals("$a_i_j$")
    #expect(unwrapped.map(\.equation.source) == ["a_{i_j}", "a_{ij}"] && unwrapped.allSatisfy { !$0.byModel })
    #expect(try await proposals(#"\tag{1} a_i_j"#).allSatisfy(\.byModel))
}

/// The README case: a pasted align* holding a typo. Needs Apple Intelligence; pins the on-device
/// model's greedy answer.
@Test(.enabled(if: Repair.unavailableReason == nil)) func pastedEnvironmentWithATypo() async throws {
    let eq = Equation(source: #"\begin{align*} a &= \alpah \\ c &= d \end{align*}"#, mode: .align)
    let p = try await Repair.propose(for: eq, error: try #require(#expect(throws: TeXError.self) { try render(eq) }))
    #expect(p.map { $0.equation.source.replacing(/\s+/, with: " ") } == [#"a &= \alpha \\ c &= d"#])
}

/// A command from a package the preamble does not load gets its standard equivalent, by rule:
/// the model, not knowing which commands exist, offered nothing for \bm or \Tr. A command not in
/// the table is left alone, even when a known name is its prefix.
@Test func missingPackageCommandsGetTheirStandardEquivalent() async throws {
    func fixed(_ source: String, _ mode: Mode = .display) async throws -> [String] {
        let eq = Equation(source: source, mode: mode)
        let e = try #require(#expect(throws: TeXError.self) { try render(eq) })
        return try await Repair.propose(for: eq, error: e).filter { !$0.byModel }.map(\.equation.source)
    }
    #expect(try await fixed(#"\bm{v} = \bm{u}"#) == [#"\boldsymbol{v} = \boldsymbol{u}"#])
    #expect(try await fixed(#"\Tr \rho + \R^n"#) == [#"\mathrm{Tr} \rho + \mathbb{R}^n"#]) // two rounds
    #expect(try await fixed(#"f(x) &\coloneqq 2x"#, .align) == [#"f(x) &\mathrel{:}= 2x"#])
    #expect(try await fixed(#"See \url{https://example.org} now."#, .text) == [#"See \texttt{https://example.org} now."#])
    #expect(try await fixed(#"\bra{\phi} A \ket{\psi} \leq \norm{A} \abs{c}"#) == [#"\langle \phi| A |\psi\rangle \leq \|A\| |c|"#])
    let prefixed = #"\Trx + 1"#
    #expect(Repair.ruleFix(prefixed, mode: .display, error: try #require(#expect(throws: TeXError.self) { try render(Equation(source: prefixed)) }).summary) == nil)
}

/// & # _ in text (prose, or \text{} inside math) are characters, not TeX's: escaped by rule. An
/// underscore between single characters (x_1) reads as math the author forgot to delimit, so
/// it is left to the model; escapes already there and formulas inside the text are kept.
@Test func textSpecialsAreEscaped() throws {
    func ruled(_ source: String, _ mode: Mode) throws -> String? {
        let e = try #require(#expect(throws: TeXError.self) { try render(Equation(source: source, mode: mode)) })
        return Repair.ruleFix(source, mode: mode, error: e.summary)
    }
    #expect(try ruled(##"Sample #2 \& sample #3 \\ R&D."##, .text) == ##"Sample \#2 \& sample \#3 \\ R\&D."##)
    #expect(try ruled(#"The file run_02.log holds $x_1$ and $c_{\text{max}}$."#, .text) == #"The file run\_02.log holds $x_1$ and $c_{\text{max}}$."#)
    #expect(try ruled(#"where x_1 is small"#, .text) == nil)
    #expect(try ruled(#"n_{\text{max_iter}} = 1"#, .display) == #"n_{\text{max\_iter}} = 1"#)
    #expect(try ruled(#"a &= b \quad \text{(R & D)} \\ c &= d"#, .align) == #"a &= b \quad \text{(R \& D)} \\ c &= d"#)
    #expect(try ruled(#"Costs $c_{\text{R&D}}$ grew."#, .text) == #"Costs $c_{\text{R\&D}}$ grew."#)
}

/// The model answers an undefined command the typo rule leaves (\sgn: under 4 letters). After a
/// typo the rule answers alone: asked too, the model added 10 answers on 26 real typos, 8 wrong
/// (\mega t -> \mathbb{M} t). Needs Apple Intelligence; pins its greedy answers.
@Test(.enabled(if: Repair.unavailableReason == nil)) func undefinedCommandsAskTheModel() async throws {
    func proposals(_ source: String) async throws -> [Repair.Proposal] {
        let eq = Equation(source: source)
        return try await Repair.propose(for: eq, error: try #require(#expect(throws: TeXError.self) { try render(eq) }))
    }
    let infinity = try await proposals(#"\int_0^\inft f(x)\,dx"#)
    #expect(infinity.map(\.equation.source) == [#"\int_0^\infty f(x)\,dx"#] && infinity.allSatisfy(\.byModel))
    let sign = try await proposals(#"\sgn(x)"#)
    #expect(sign.map(\.equation.source) == [#"\operatorname{sgn}(x)"#] && sign.allSatisfy(\.byModel))
    let typo = try await proposals(#"\mega t"#)
    #expect(typo.map(\.equation.source) == [#"\omega t"#] && typo.allSatisfy { !$0.byModel })
}

/// A substitute has one right answer, like an unwrap, so what follows starts after it: a
/// second error in the same source is then repaired too (here by the double-subscript rule).
/// Not \bra and \ket: next to each other they meant ⟨a|b⟩ under physics, not ⟨a||b⟩.
@Test func substitutesHandOn() async throws {
    let eq = Equation(source: #"\bm{v} + a_i_j"#)
    let p = try await Repair.propose(for: eq, error: try #require(#expect(throws: TeXError.self) { try render(eq) }))
    #expect(p.map(\.equation.source) == [#"\boldsymbol{v} + a_{i_j}"#, #"\boldsymbol{v} + a_{ij}"#])
    let undefined = { (name: String) in "! Undefined control sequence.\nl.1 " + name }
    #expect(Repair.substitute(#"\bm{v}"#, error: undefined(#"\bm"#), certainOnly: true) == #"\boldsymbol{v}"#)
    #expect(Repair.substitute(#"\bra{a}\ket{b}"#, error: undefined(#"\bra"#), certainOnly: true) == nil)
    #expect(Repair.substitute(#"\bra{a}\ket{b}"#, error: undefined(#"\bra"#)) == #"\langle a|\ket{b}"#)
}

/// A \url argument keeps the escapes written in it and prints a backslash or a caret, so its
/// \texttt compiles.
@Test func urlArgumentsCompileInTexttt() throws {
    for (url, expected) in [
        (#"\url{https://ex.org/~me/a_b#c}"#, ##"\texttt{https://ex.org/\textasciitilde{}me/a\_b\#c}"##),
        (#"\url{a\_b}"#, #"\texttt{a\_b}"#),
        (#"\url{a^b}"#, #"\texttt{a\textasciicircum{}b}"#),
        (#"\url{C:\Users\me}"#, #"\texttt{C:\textbackslash{}Users\textbackslash{}me}"#),
    ] {
        let fixed = try #require(Repair.substituting(#"\url"#, in: url))
        #expect(fixed == expected)
        #expect(throws: Never.self) { try render(Equation(source: "See " + fixed + " now.", mode: .text)) }
    }
}

/// & in an alignment written in prose is TeX's (also with a space, \begin {tabular}); keys and
/// file names keep their _ (with an optional argument before them, and every \ref- or \cite-
/// like command); comments and \verb, \verb* are as written; _ after a single letter (a_ij,
/// x_max) reads as math, left alone.
@Test func textSpecialsSpareWhatIsNotText() throws {
    #expect(Repair.escapingTextSpecials(#"R&D grew: \begin{align*} a &= b \\ c &= d \end{align*}"#, mode: .text)
            == #"R\&D grew: \begin{align*} a &= b \\ c &= d \end{align*}"#)
    #expect(Repair.escapingTextSpecials(#"R&D: \begin{tabular}{cc} a & b \end{tabular}"#, mode: .text)
            == #"R\&D: \begin{tabular}{cc} a & b \end{tabular}"#)
    #expect(Repair.escapingTextSpecials(#"\begin {tabular}{cc} a & b \end {tabular} R&D"#, mode: .text)
            == #"\begin {tabular}{cc} a & b \end {tabular} R\&D"#)
    #expect(Repair.escapingTextSpecials(#"See \ref{sec_intro} for R&D."#, mode: .text) == #"See \ref{sec_intro} for R\&D."#)
    #expect(Repair.escapingTextSpecials(#"\nameref{s_a}, \cpageref{s_b}, \parencite{smith_2020}, \hyperref[s_c]{intro}: R&D"#, mode: .text)
            == #"\nameref{s_a}, \cpageref{s_b}, \parencite{smith_2020}, \hyperref[s_c]{intro}: R\&D"#)
    #expect(Repair.escapingTextSpecials(#"\includegraphics[width=2cm]{my_fig} R&D"#, mode: .text)
            == #"\includegraphics[width=2cm]{my_fig} R\&D"#)
    #expect(Repair.escapingTextSpecials("R&D % costs in $ here\nand Q&A", mode: .text) == "R\\&D % costs in $ here\nand Q\\&A")
    #expect(Repair.escapingTextSpecials(#"Type \verb|a&b| for R&D."#, mode: .text) == #"Type \verb|a&b| for R\&D."#)
    #expect(Repair.escapingTextSpecials(#"\verb*|a b| R&D"#, mode: .text) == #"\verb*|a b| R\&D"#)
    #expect(Repair.escapingTextSpecials(#"where a_ij are the entries and x_max is large"#, mode: .text) == nil)
}

/// A rule changes what the error names and nothing else: a body starting with a brace group, a
/// command before a double superscript, a link, two formulas with their own dollars.
@Test func rulesKeepWhatTheyDoNotFix() async throws {
    func error(_ source: String, _ mode: Mode) throws -> TeXError {
        try #require(#expect(throws: TeXError.self) { try render(Equation(source: source, mode: mode)) })
    }
    func fixed(_ source: String, _ mode: Mode = .display) async throws -> [String] {
        try await Repair.propose(for: Equation(source: source, mode: mode), error: error(source, mode)).map(\.equation.source)
    }
    #expect(try await fixed(#"\begin{equation}{a+b}^2\end{equation}"#) == ["{a+b}^2"])
    #expect(try await fixed(#"\begin{alignat*}{2} a &= b \\ c &= d \end{alignat*}"#) == [#"\begin{aligned} a &= b \\ c &= d \end{aligned}"#])
    #expect(try await fixed(#"\alpha^2^3"#) == [#"{\alpha^2}^3"#])
    let link = #"see \href{https://example.org}{the site}"#
    #expect(Repair.ruleFix(link, mode: .text, error: try error(link, .text).summary) == nil)
    #expect(Repair.ruleFix("$a$ + $b$", mode: .display, error: try error("$a$ + $b$", .display).summary) == nil)
}

/// Repair is offered for what TeX said about the source, not for a missing engine or a timeout,
/// and only with Apple Intelligence: without it, nothing is offered, rules included.
@Test func repairIsOfferedForTeXErrorsOnly() throws {
    let eq = Equation(source: "$x$") // the delimiter rule would apply to any error
    #expect(!Repair.canTry(eq, error: TeXError(summary: "TeX timed out after 10 s", log: "")))
    #expect(!Repair.canTry(eq, error: TeXError(summary: "pdflatex not found in /nowhere", log: "")))
    let pasted = Equation(source: #"\[ E = mc^2 \]"#) // a rule fixes it
    let error = try #require(#expect(throws: TeXError.self) { try render(pasted) })
    #expect(Repair.canTry(pasted, error: error) == (Repair.unavailableReason == nil))
}

/// The rules run on a Repair press, over sources from reopened PDFs: the environment rule must
/// stay linear (it took 30 s at 76 KB, quadratic).
@Test func environmentRuleIsLinear() {
    let source = String(repeating: #"\begin{equation} x "#, count: 4000)
    let start = ContinuousClock.now
    #expect(Repair.ruleFix(source, mode: .display, error: "! LaTeX Error: Bad math environment delimiter.") == nil)
    #expect(ContinuousClock.now - start < .seconds(2))
}

/// The log is read after every render that compiles, and a reopened preamble writes what it
/// likes into it: 4000 warning lines with an unclosed key took 40 s per render. The preamble's
/// packages and the references are read on a Repair press. Each took 6-40 s here, quadratic.
@Test func logAndPreambleScansAreLinear() {
    func timed<T>(_ work: () -> T) -> (result: T, time: Duration) {
        let start = ContinuousClock.now
        let result = work()
        return (result, ContinuousClock.now - start)
    }
    let keys = timed { unresolvedReferences(inLog: String(repeating: "LaTeX Warning: Reference `x\n", count: 4000)) }
    #expect(keys.result.isEmpty && keys.time < .seconds(2))
    let braces = timed { Repair.packages(in: String(repeating: "\\usepackage{x\n", count: 4000)) }
    #expect(braces.result.isEmpty && braces.time < .seconds(2))
    let brackets = timed { Repair.packages(in: String(repeating: "\\usepackage[x\n", count: 8000)) }
    #expect(brackets.result.isEmpty && brackets.time < .seconds(2))
    #expect(timed { Repair.removingReferences(String(repeating: "\\cite[x ", count: 4000), keys: ["x"]) }.time < .seconds(2))
    // options and keys still read as before
    #expect(Repair.packages(in: #"\usepackage[opt={a,b}]{amsmath, physics}"#) == ["amsmath", "physics"])
    #expect(Repair.removingReferences(#"By \cite[see][p.~2]{b}."#, keys: ["b"]) == "By.")
}

/// A run of blanks before something that does not match: every start inside the run rescanned
/// it (`[ \t]*` leading the patterns), 21 s for numbering and 7 s for references at 20,000
/// spaces, on a Repair press over a reopened source. The removals still take the spaces before.
@Test func repairScansAreLinearOnBlanks() {
    func timed(_ work: () -> Void) -> Duration {
        let start = ContinuousClock.now
        work()
        return ContinuousClock.now - start
    }
    let blanks = String(repeating: " ", count: 20000)
    #expect(timed { _ = Repair.ruleFix(blanks + #"x \tag{1}"#, mode: .display, error: #"! Package amsmath Error: \tag not allowed here."#) } < .seconds(2))
    #expect(timed { _ = Repair.removingReferences(blanks + #"x \ref{a}"#, keys: ["a"]) } < .seconds(2))
    #expect(timed { _ = Repair.packages(in: #"\usepackage"# + blanks + "x") } < .seconds(2))
    #expect(Repair.ruleFix(#"a \tag{1}  \label{x}\notag b"#, mode: .display, error: #"\tag"#) == "a b")
    #expect(Repair.removingReferences("x \t~\\ref{a} y \\cite{b}", keys: ["a"]) == #"x y \cite{b}"#)
    #expect(Repair.packages(in: #"\usepackage [opt] {a}\usepackage{b}"#) == ["a", "b"])
}

/// \ref and \cite compile and print ??: the log names them, the rule removes them.
@Test func unresolvedReferencesAreFoundAndRemoved() async throws {
    let eq = Equation(source: #"By Eq.~\ref{eq:two} and \cite{knuth,lamport}, $x=y$."#, mode: .text)
    let keys = try renderReporting(eq).unresolved
    #expect(keys == ["eq:two", "knuth", "lamport"])
    let p = try #require(await Repair.withoutReferences(eq, keys: keys))
    #expect(p.equation.source == "By Eq. and, $x=y$." && !p.byModel)
    // TeX wraps a long key across log lines
    #expect(unresolvedReferences(inLog: "LaTeX Warning: Reference `eq:a-long-\nlabel' on page 1 undefined on input line 4.") == ["eq:a-long-label"])
    // ... and inside "on page" for keys of 45-50 characters
    let long = "eq:" + String(repeating: "k", count: 45)
    #expect(try renderReporting(Equation(source: #"See \ref{"# + long + "}.", mode: .text)).unresolved == [long])
    // a key that resolves stays
    #expect(Repair.removingReferences(#"\eqref{a} \cite{b,c}"#, keys: ["a", "b"]) == #" \cite{b,c}"#)
}

/// What the editor highlights after a repair: the characters the repair wrote, in the fixed
/// source's UTF-16 offsets (NSTextView ranges); empty when it only deleted.
@Test func repairMarksOnlyWhatItWrote() {
    #expect(Repair.changedRange(from: #"\alpah + 1"#, to: #"\alpha + 1"#) == NSRange(location: 4, length: 2))
    #expect(Repair.changedRange(from: #"\frac{a}{b"#, to: #"\frac{a}{b}"#) == NSRange(location: 10, length: 1))
    // a repeated letter: prefix and suffix must not overlap (aa -> aaa wrote one a)
    #expect(Repair.changedRange(from: "aa", to: "aaa") == NSRange(location: 2, length: 1))
    #expect(Repair.changedRange(from: #"x \ref{a} y"#, to: "x  y").length == 0)
    // offsets in UTF-16, as NSTextView counts: the emoji is two units
    #expect(Repair.changedRange(from: "😀 \\alpah", to: "😀 \\alpha") == NSRange(location: 7, length: 2))
    #expect(Repair.changedRange(from: "same", to: "same").length == 0)
}

/// What the error box's fix button says: the whole command the repair touches as it reads
/// after the repair, struck through only when the repair removes it.
@Test func fixLabelNamesTheCommandItLeaves() {
    // "-" marks a label struck through
    func label(_ old: String, _ new: String) -> String? {
        Repair.fixLabel(from: old, to: new).map { ($0.removes ? "-" : "") + $0.text }
    }
    #expect(label(#"a + \mahcal{P}"#, #"a + \mathcal{P}"#) == #"\mathcal"#)
    // a long one (a pasted environment unwrapped) keeps both ends: where the fix starts and ends
    #expect(label("\\begin{equation}\n  i\\hbar\\frac{\\partial}{\\partial t}\\Psi = \\hat{H}\\Psi\n\\end{equation}",
                  #"i\hbar\frac{\partial}{\partial t}\Psi = \hat{H}\Psi"#) == #"i\hbar\frac{\… = \hat{H}\Psi"#)
    // letters taken out of a name rename it: the new name, not the old one struck
    #expect(label(#"\hbar + \betta"#, #"\hbar + \beta"#) == #"\beta"#)
    #expect(label(#"\alphaa + b"#, #"\alpha + b"#) == #"\alpha"#)
    #expect(label("x^{2}}", "x^{2}") == "-}")
    #expect(label(#"a \right) b"#, "a  b") == #"-\right)"#)
    // a brace between letters removed: still a removal, not the word it joins
    #expect(label("a}b", "ab") == "-}")
    #expect(label(#"\betaa"#, #"\betaa"#) == nil)
    // an insertion that starts a command takes no letters from before it, and a control symbol
    // keeps its character
    #expect(label("Profit & loss", #"Profit \& loss"#) == #"\&"#)
    #expect(label("R&D", #"R\&D"#) == #"\&"#)
    #expect(label(#"\frac{a}{\beta"#, #"\frac{a}{\beta}"#) == "}")
    #expect(label(#"\frac{a}{b"#, #"\frac{a}{b}"#) == "}")
    #expect(label(#"\left(x"#, #"\left(x\right)"#) == #"\right)"#)
    // and one ending in a brace takes no letters after it
    #expect(label(#"\frac{a}b}"#, #"\frac{a}{b}"#) == "{")
}

/// Where the error's mark goes once a repair lands: the squiggle settles there.
@Test func errorSpanIsCarriedThroughTheRepair() {
    // \betta at 8: the deleted t shrinks it to \beta
    #expect(Repair.carried(NSRange(location: 8, length: 6), from: #"\hbar + \betta"#, to: #"\hbar + \beta"#) == NSRange(location: 8, length: 5))
    #expect(Repair.carried(NSRange(location: 4, length: 7), from: #"a + \mahcal{P}"#, to: #"a + \mathcal{P}"#) == NSRange(location: 4, length: 8))
    // the marked } removed: nothing left
    #expect(Repair.carried(NSRange(location: 5, length: 1), from: "x^{2}}", to: "x^{2}").length == 0)
    // a change after the span keeps it, one before moves it
    #expect(Repair.carried(NSRange(location: 5, length: 1), from: #"\frac{a}{b"#, to: #"\frac{a}{b}"#) == NSRange(location: 5, length: 1))
    #expect(Repair.carried(NSRange(location: 7, length: 6), from: #"\left( \alpah"#, to: #"\left(\alpah"#) == NSRange(location: 6, length: 6))
    // an insertion right after the span continuing its name, or right before it making it a
    // command, belongs to it
    #expect(Repair.carried(NSRange(location: 0, length: 7), from: #"\epsilo + 1"#, to: #"\epsilon + 1"#) == NSRange(location: 0, length: 8))
    #expect(Repair.carried(NSRange(location: 7, length: 1), from: "Profit & loss", to: #"Profit \& loss"#) == NSRange(location: 7, length: 2))
}

/// The model's answers on real formulas (27 Dec corpus eval): it adds content that compiles,
/// so the compile check passes it. An answer may add commands only for those, and the non-ASCII
/// characters, it removes; closing a pair (\left \right, \begin \end) and \text around a
/// non-ASCII word are fixes.
@Test(arguments: [
    // invented: refused
    (#"\mathbb{Z"#, #"\mathbb{Z}^n \subset \mathbb{R}^n"#, false),
    (#"\vb{G_c(z)"#, #"\norm{\vb{G_c(z)}}"#, false),
    (#"\nu=\{1, 2,\ldts, N_{\rm b}\}"#, #"\nu=\{1, 2,\langle\text{d} \rangle, N_{\rm b}\}"#, false),
    (#"\theta^A_{3\igma}"#, #"\theta^A_{3\boldsymbol{\Sigma}}"#, false),
    (#"H_{\textimp}}"#, #"\mathbb{H}_{\text{imp}}"#, false),
    (#"\tildeB}/2"#, #"\tilde{\mathcal{B}}/2"#, false),
    (#"\mathcal{P} = τ_x\mathcal{K}"#, #"\mathcal{P} = \tau_{\text{x}}\mathcal{K}"#, false),
    // fixes: kept
    (#"\alpah + 1"#, #"\alpha + 1"#, true),
    (#"\betaa"#, #"\beta a"#, true),
    (#"\sgn(x)"#, #"\operatorname{sgn}(x)"#, true),
    (#"x ∈ ℝ"#, #"x \in \mathbb{R}"#, true),
    (#"\left\| v \|_2"#, #"\left\| v \right\|_2"#, true),
    (#"\begin{aligned} a &= b \\ c &= d"#, #"\begin{aligned} a &= b \\ c &= d \end{aligned}"#, true),
    ("x où y", #"x \text{où} y"#, true),
    (#"\frac{1}{2"#, #"\frac{1}{2}"#, true),
    // a package's command written out (review of c7304f9: refused, the old code repaired them)
    (#"\braket{\phi}{\psi}"#, #"\langle\phi\mid\psi\rangle"#, true),
    (#"\pdv{f}{x}"#, #"\frac{\partial f}{\partial x}"#, true),
    // a standard command swapped does not pay for invented ones (second review)
    (#"\nu=\{1, 2,\ldts, N_{\rm b}\}"#, #"\nu=\{1, 2,\langle\text{d} \rangle, N_{\mathrm{b}}\}"#, false),
    (#"\mathbb{Z \to Y"#, #"\mathbb{Z}^n \subset \mathbb{R}^n \rightarrow Y"#, false),
    (#"H_{\textimp}} \le 1"#, #"\mathbb{H}_{\text{imp}} \leq 1"#, false),
    // nor an amssymb name that only unicode-math's table lists
    (#"\mathbb{Z \approxeq Y"#, #"\mathbb{Z}^n \subset \mathbb{R}^n \simeq Y"#, false),
]) func modelAnswersInventNothing(source: String, answer: String, kept: Bool) {
    #expect(Repair.inventsNothing(answer, from: source) == kept)
}

/// The vocabulary follows the preamble: a package's commands only when it is loaded, and what
/// the preamble defines.
@Test func misspeltCommandsMatchThePreamble() {
    let physics = "\\documentclass{article}\n\\usepackage{amsmath}\n\\usepackage{physics}"
    #expect(Repair.nearestCommand(to: #"\laplacain"#, preamble: physics) == #"\laplacian"#)
    #expect(Repair.nearestCommand(to: #"\laplacain"#, preamble: Equation.defaultPreamble) == nil)
    // commented out: not loaded
    #expect(Repair.nearestCommand(to: #"\laplacain"#, preamble: "% \\usepackage{physics}") == nil)
    // a known name plus letters reads as glued (\exp vl): the readings' case
    #expect(Repair.nearestCommand(to: #"\expvl"#, preamble: physics) == nil)
    // a command of a package that is not loaded is no typo
    #expect(Repair.nearestCommand(to: #"\href"#, preamble: Equation.defaultPreamble) == nil)
    #expect(Repair.nearestCommand(to: #"\textcolor"#, preamble: Equation.defaultPreamble) == nil)
    // unicode-math's names are no typos, never what a typo meant (a math font loads it):
    // \Lbrack is no \rbrack, \sqiint no \sqint
    let unicodeMath = Equation.defaultPreamble + "\n\\usepackage{unicode-math}"
    #expect(Repair.nearestCommand(to: #"\Lbrack"#, preamble: unicodeMath) == nil)
    #expect(Repair.nearestCommand(to: #"\sqiint"#, preamble: unicodeMath) == nil)
    #expect(Repair.nearestCommand(to: #"\Simga"#, preamble: unicodeMath) == #"\Sigma"#)
    let defined = "\\newcommand{\\Hamil}{\\mathcal{H}}\n\\DeclareMathOperator{\\sign}{sgn}\n\\def\\kB{k_B}"
    #expect(Repair.nearestCommand(to: #"\Hamli"#, preamble: defined) == #"\Hamil"#)
    #expect(Repair.nearestCommand(to: #"\sigb"#, preamble: defined) == #"\sign"#)
    // TeX names the macro whose body holds the undefined command: the macro is no typo
    #expect(Repair.nearestCommand(to: #"\sign"#, preamble: "\\newcommand{\\sign}{\\operatornme{sign}}") == nil)
}
