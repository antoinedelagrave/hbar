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

/// A misspelt command's nearest known commands, grouped likeliest first: a swap, then a missing
/// letter, an extra one, a wrong one, each kind by frequency; a command glued to a letter
/// (\betaa) reads two ways, \beta a then \beta, unless the command takes an argument
/// (\mathbbm{1} is \mathbb{1}, not \mathbb m{1}).
@Test func misspeltCommandsGetTheNearestKnownOnes() {
    func misspelt(_ source: String, _ name: String) -> [String]? {
        Repair.misspellings(source, error: "! Undefined control sequence.\nl.1 " + name)?.first
    }
    #expect(misspelt(#"\langle u, v \rangel"#, #"\rangel"#) == [#"\langle u, v \rangle"#])
    #expect(misspelt(#"x \tiems y"#, #"\tiems"#) == [#"x \times y"#])
    #expect(misspelt(#"\int_0^\inft f(x)\,dx"#, #"\inft"#) == [#"\int_0^\infty f(x)\,dx"#]) // not \int: extra letter ranks after missing
    #expect(misspelt(#"\alpha + \betaa"#, #"\betaa"#) == [#"\alpha + \beta a"#, #"\alpha + \beta"#])
    #expect(misspelt(#"\mathbbm{1}"#, #"\mathbbm"#) == [#"\mathbb{1}"#])
}

/// The model answers an undefined command first; the misspelling rule only when it gives nothing
/// that compiles: one edit on a short name lands on another command that compiles (\sgn ->
/// \sin, \RR -> \Re, \dv -> \div), where the model wrote \operatorname{sgn}, \mathbb{R},
/// \frac{df}{dx}. Needs Apple Intelligence; pins its greedy answers.
@Test(.enabled(if: Repair.unavailableReason == nil)) func undefinedCommandsAskTheModelFirst() async throws {
    func proposals(_ source: String) async throws -> [Repair.Proposal] {
        let eq = Equation(source: source)
        return try await Repair.propose(for: eq, error: try #require(#expect(throws: TeXError.self) { try render(eq) }))
    }
    let infinity = try await proposals(#"\int_0^\inft f(x)\,dx"#)
    #expect(infinity.map(\.equation.source) == [#"\int_0^\infty f(x)\,dx"#] && infinity.allSatisfy(\.byModel))
    let sign = try await proposals(#"\sgn(x)"#)
    #expect(sign.map(\.equation.source) == [#"\operatorname{sgn}(x)"#] && sign.allSatisfy(\.byModel))
}

/// Names the misspelling rule leaves alone: a package's command (\ket\psi has no brace for the
/// substitute, and is no typo of \ker), a name of one or two letters (one edit changes half of
/// it), one wrong letter in three (\sgn is not \sin). What follows the command is read after
/// that command, not after a longer one starting with its name (\tilde{y} before \tild,).
@Test func misspellingsLeaveNamesThatAreNotTypos() {
    func misspelt(_ source: String, _ name: String) -> [[String]]? {
        Repair.misspellings(source, error: "! Undefined control sequence.\nl.1 " + name)
    }
    #expect(misspelt(#"\sgn(x)"#, #"\sgn"#) == nil)
    #expect(misspelt(#"\RR^n"#, #"\RR"#) == nil)
    #expect(misspelt(#"\dv{f}{x}"#, #"\dv"#) == nil)
    #expect(misspelt(#"\e^{i\pi}"#, #"\e"#) == nil)
    #expect(misspelt(#"\ce{H2O}"#, #"\ce"#) == nil)
    #expect(misspelt(#"\ket\psi"#, #"\ket"#) == nil)
    #expect(misspelt(#"x = \tild,"#, #"\tild"#) == nil)
    #expect(misspelt(#"x = \tilde{y} + \tild,"#, #"\tild"#) == nil)
}

/// A substitute has one right answer, like an unwrap, so what follows starts after it: a
/// misspelling in the same source is then repaired too (it was never, either rule alone).
@Test func substitutesHandOn() async throws {
    let eq = Equation(source: #"\bm{v} = \alpah"#)
    let p = try await Repair.propose(for: eq, error: try #require(#expect(throws: TeXError.self) { try render(eq) }))
    #expect(p.first?.equation.source == #"\boldsymbol{v} = \alpha"#)
}

/// & in an alignment written in prose is TeX's; keys and file names keep their _ (with an
/// optional argument before them); comments and \verb are as written; \url's characters are
/// escaped in its \texttt; _ after a single letter (a_ij, x_max) reads as math, left alone.
@Test func textSpecialsSpareWhatIsNotText() throws {
    #expect(Repair.escapingTextSpecials(#"R&D grew: \begin{align*} a &= b \\ c &= d \end{align*}"#, mode: .text)
            == #"R\&D grew: \begin{align*} a &= b \\ c &= d \end{align*}"#)
    #expect(Repair.escapingTextSpecials(#"R&D: \begin{tabular}{cc} a & b \end{tabular}"#, mode: .text)
            == #"R\&D: \begin{tabular}{cc} a & b \end{tabular}"#)
    #expect(Repair.escapingTextSpecials(#"See \ref{sec_intro} for R&D."#, mode: .text) == #"See \ref{sec_intro} for R\&D."#)
    #expect(Repair.escapingTextSpecials(#"\includegraphics[width=2cm]{my_fig} R&D"#, mode: .text)
            == #"\includegraphics[width=2cm]{my_fig} R\&D"#)
    #expect(Repair.escapingTextSpecials("R&D % costs in $ here\nand Q&A", mode: .text) == "R\\&D % costs in $ here\nand Q\\&A")
    #expect(Repair.escapingTextSpecials(#"Type \verb|a&b| for R&D."#, mode: .text) == #"Type \verb|a&b| for R\&D."#)
    #expect(Repair.escapingTextSpecials(#"where a_ij are the entries and x_max is large"#, mode: .text) == nil)
    let url = #"See \url{https://ex.org/~me/a_b#c} now."#
    let e = try #require(#expect(throws: TeXError.self) { try render(Equation(source: url, mode: .text)) })
    #expect(Repair.ruleFix(url, mode: .text, error: e.summary) == ##"See \texttt{https://ex.org/\textasciitilde{}me/a\_b\#c} now."##)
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
