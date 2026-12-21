import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Repair of a source TeX rejects. Rules first: what has one right answer (a pasted environment,
/// numbering, references, pasted delimiters) or exactly two (`a_i_j`, `\betaa`) is fixed
/// without the model, so nothing is invented. Then the on-device Apple Foundation Model
/// (macOS 26+, every mode). Every proposal is rendered and offered only if it
/// compiles; compiling is not being right, so front ends show it for the person to accept.
public enum Repair {
    public struct Proposal: Equatable, Sendable {
        public let equation: Equation
        /// Written by Apple Intelligence rather than by a rule: front ends say so.
        public let byModel: Bool
    }

    /// What the model sees for a mode: align rows inside aligned, text inside \text{...}
    /// (where $...$ works again), display and inline as they are. The instructions speak of a
    /// display formula, so every mode is shown as one.
    static func framed(_ source: String, mode: Mode) -> String {
        switch mode {
        case .display, .inline: source
        case .align: "\\begin{aligned} \(source) \\end{aligned}"
        case .text: "\\text{\(source)}"
        }
    }

    /// The source again from the model's answer: the frame removed when it kept it.
    static func unframed(_ answer: String, mode: Mode) -> String {
        let a = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        switch mode {
        case .display, .inline: return a
        case .align:
            guard let m = a.wholeMatch(of: /\\begin\{aligned\}\s*([\s\S]*?)\s*\\end\{aligned\}/) else { return a }
            return String(m.1)
        case .text:
            guard a.hasPrefix("\\text{"), a.hasSuffix("}") else { return a }
            return String(a.dropFirst(6).dropLast())
        }
    }

    /// Why the model cannot run here, in words for the person; nil when it is ready.
    public static var unavailableReason: String? {
        #if canImport(FoundationModels)
        guard #available(macOS 26, *) else { return "AI repair needs macOS 26 or later." }
        switch SystemLanguageModel.default.availability {
        case .available: return nil
        case .unavailable(.deviceNotEligible): return "This Mac does not support Apple Intelligence."
        case .unavailable(.appleIntelligenceNotEnabled): return "Apple Intelligence is turned off."
        case .unavailable(.modelNotReady): return "The Apple Intelligence model is not ready yet."
        case .unavailable: return "Apple Intelligence is unavailable."
        }
        #else
        return "AI repair needs macOS 26 or later."
        #endif
    }

    /// Something can be tried: the error is TeX's, about the source, and a rule applies or the
    /// model can run.
    public static func canTry(_ eq: Equation, error: TeXError) -> Bool {
        // not done: without the model, the readings rule alone still offers the button for any
        // undefined command of 3+ letters (it splits all of them), mostly ending in no repair
        guard error.fromLog else { return false }
        return ruleFix(eq.source, mode: eq.mode, error: error.summary) != nil || readingCandidates(eq.source, error: error.summary) != nil
            || unavailableReason == nil
    }

    /// Repairs that compile, likelier first: one, two when the source reads two ways, or none.
    public static func propose(for eq: Equation, error: TeXError, options: CompileOptions = CompileOptions()) async throws -> [Proposal] {
        // rules, a few rounds: unwrapping an environment can uncover a \tag error
        // not done: giving readings and the model the person's source when the rules end in a
        // failure (they get the rules' output: it helps after an unwrapped environment, misleads
        // after a rule that made things worse)
        var current = eq, failure = error
        for _ in 0..<3 {
            guard let fixed = ruleFix(current.source, mode: current.mode, error: failure.summary), fixed != current.source else { break }
            current.source = fixed
            guard let next = await self.failure(of: current, options: options) else { return [Proposal(equation: current, byModel: false)] }
            failure = next
            try Task.checkCancellation()
        }
        guard failure.fromLog else { return [] } // a fix that timed out: nothing to tell the model
        if let pairs = readingCandidates(current.source, error: failure.summary) {
            for pair in pairs {
                var readings: [Proposal] = []
                for source in pair {
                    var e = current
                    e.source = source
                    if await self.failure(of: e, options: options) == nil { readings.append(Proposal(equation: e, byModel: false)) }
                }
                // the first of a pair is the reading that keeps every letter; without it the pair is wrong
                if readings.first?.equation.source == pair.first { return readings }
                try Task.checkCancellation()
            }
        }
        return try await askModel(current, error: failure, options: options)
    }

    /// The source without the references TeX could not resolve, if that compiles.
    public static func withoutReferences(_ eq: Equation, keys: [String], options: CompileOptions = CompileOptions()) async -> Proposal? {
        var e = eq
        e.source = removingReferences(eq.source, keys: Set(keys))
        guard e.source != eq.source, await failure(of: e, options: options) == nil else { return nil }
        return Proposal(equation: e, byModel: false)
    }

    private static func failure(of eq: Equation, options: CompileOptions) async -> TeXError? {
        await Task.detached {
            do { _ = try render(eq, options: options); return nil } catch { return error as? TeXError ?? TeXError(summary: "\(error)", log: "") }
        }.value
    }

    private static func askModel(_ eq: Equation, error: TeXError, options: CompileOptions) async throws -> [Proposal] {
        #if canImport(FoundationModels)
        guard #available(macOS 26, *), unavailableReason == nil else { return [] }
        let session = LanguageModelSession(instructions: instructions)
        // the preamble decides which commands exist: \ket is right under physics, not without it
        let loaded = packages(in: eq.preamble + "\n" + ((try? options.fontPreamble()) ?? ""))
        let reply = try await session.respond(to: prompt(source: framed(eq.source, mode: eq.mode), error: error.summary, packages: loaded), options: greedy)
        var proposals: [Proposal] = []
        // one answer: two readings come from rules only, the model is not asked for them
        if let answer = answers(from: reply.content).first, case let source = unframed(answer, mode: eq.mode), source != eq.source {
            try Task.checkCancellation()
            var fixed = eq
            fixed.source = source
            if await failure(of: fixed, options: options) == nil { proposals.append(Proposal(equation: fixed, byModel: true)) }
        }
        try Task.checkCancellation()
        return proposals
        #else
        return []
        #endif
    }

    // MARK: rules

    static let displayEnvironments = "equation|align|gather|multline|flalign|alignat|eqnarray|displaymath"
    // computed: a Regex is not Sendable, so it cannot be a stored static. Each eats the spaces
    // before it, so a removal leaves no double space
    static var numbering: Regex<Substring> { /[ \t]*(?:\\(?:label|tag\*?)\s*\{[^{}]*\}|\\(?:nonumber|notag)(?![A-Za-z]))/ }
    /// Reference and citation commands (\href, a link, is neither).
    static let referenceNames = "(?:eq|page|auto|name|c|C|v|V|cpage|Cpage)?ref|[A-Za-z]*cite[A-Za-z]*"
    static var reference: Regex<(Substring, Substring, Substring)> {
        try! Regex(#"[ \t]*~?\\("# + referenceNames + #")\*?(?:\[[^\]]*\]){0,2}\{([^{}]*)\}"#, as: (Substring, Substring, Substring).self)
    }

    /// One mechanical fix for the error, or nil when no rule applies.
    static func ruleFix(_ source: String, mode: Mode, error: String) -> String? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        // delimiters pasted with the formula; not `$a$ + $b$`, two formulas
        if mode != .text {
            for (open, close) in [("$$", "$$"), ("\\[", "\\]"), ("\\(", "\\)"), ("$", "$")]
            where trimmed.count > open.count + close.count && trimmed.hasPrefix(open) && trimmed.hasSuffix(close) {
                let inner = trimmed.dropFirst(open.count).dropLast(close.count)
                if !inner.contains(open), !inner.contains(close) { return String(inner).trimmingCharacters(in: .whitespaces) }
            }
        }
        // a whole display environment pasted into math: its content, numbering removed
        if mode != .text, error.contains("allowed only in paragraph mode") || error.contains("Bad math environment delimiter")
            || error.contains("Erroneous nesting of equation structures"),
           let (range, name, content) = pastedEnvironment(in: source) {
            var body = content.replacing(numbering, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            if mode != .align, body.contains("&") || body.contains("\\\\") {
                let wrapper = name.hasPrefix("gather") || name.hasPrefix("multline") ? "gathered" : "aligned"
                body = "\\begin{\(wrapper)} \(body) \\end{\(wrapper)}"
            }
            return source.replacingCharacters(in: range, with: body)
        }
        // numbering: nothing is numbered in a formula on its own
        if error.contains("\\tag") || error.contains("\\label") || error.contains("\\nonumber") || error.contains("\\notag"),
           source.contains(numbering) {
            return source.replacing(numbering, with: "")
        }
        // a double superscript: a power of a power, {x^2}^3 (the tower x^{2^3} would need braces
        // the author left out); the base may be a command, taken whole (\alpha, not its a)
        if error.contains("Double superscript"),
           let m = source.firstMatch(of: /(\\[A-Za-z]+|[A-Za-z0-9])((?:_(?:[A-Za-z0-9]|\{[^{}]*\}))?)\^([A-Za-z0-9]|\{[^{}]*\})\^([A-Za-z0-9]|\{[^{}]*\})/) {
            return source.replacingCharacters(in: m.range, with: "{\(m.output.1)\(m.output.2)^\(m.output.3)}^\(m.output.4)")
        }
        // a reference command that is not defined here (\cref without cleveref): nothing to refer to
        if error.contains("Undefined control sequence"), let name = undefinedCommand(in: error),
           name.dropFirst().wholeMatch(of: try! Regex(referenceNames)) != nil {
            let fixed = source.replacing(reference) { $0.output.1 == name.dropFirst() ? "" : $0.output.0 }
            return fixed != source ? fixed : nil
        }
        return nil
    }

    /// A display environment in the source: the first one closed, with its opener. Linear: each
    /// closer is found first, then the last opener before it, after the previous closer (an
    /// opener-first lazy search to the closer took 30 s on 76 KB of unclosed openers).
    static func pastedEnvironment(in source: String) -> (range: Range<String.Index>, name: String, content: Substring)? {
        var floor = source.startIndex
        for end in source.matches(of: try! Regex(#"\\end\{((?:"# + displayEnvironments + #")\*?)\}"#, as: (Substring, Substring).self)) {
            let name = String(end.output.1)
            if let begin = source.range(of: "\\begin{\(name)}", options: .backwards, range: floor..<end.range.lowerBound) {
                var start = begin.upperBound
                // alignat's column count, the one argument among these environments
                if name.hasPrefix("alignat"), let count = source[start...].prefixMatch(of: /\s*\{\d+\}/) { start = count.range.upperBound }
                return (begin.lowerBound..<end.range.upperBound, name, source[start..<end.range.lowerBound])
            }
            floor = end.range.upperBound
        }
        return nil
    }

    /// The source with \ref-like and \cite-like commands removed when all their keys are in `keys`.
    static func removingReferences(_ source: String, keys: Set<String>) -> String {
        source.replacing(reference) { m in
            let refs = m.output.2.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            return refs.allSatisfy(keys.contains) ? "" : m.output.0
        }
    }

    /// The command TeX could not find: the last control word of the error's context line.
    static func undefinedCommand(in error: String) -> String? {
        guard let line = error.components(separatedBy: "\n").last(where: { $0.hasPrefix("l.") }),
              let m = line.trimmingCharacters(in: .whitespaces).firstMatch(of: /(\\[A-Za-z]+)$/) else { return nil }
        return String(m.1)
    }

    /// Pairs of readings, each pair likelier first, for errors that read exactly two ways:
    /// a double subscript (a_i_j: a_{i_j} or a_{ij}) and a command glued to letters (\betaa:
    /// \beta a or \beta, tried for one or two trailing letters). Nil when neither applies.
    // not done: a misspelling whose prefix is a command also splits (\inft: \in ft | \in), and
    // the model is then never asked; narrowing the heads (Greek letters, say) would stop it
    static func readingCandidates(_ source: String, error: String) -> [[String]]? {
        if error.contains("Double subscript"), let m = source.firstMatch(of: /_([A-Za-z0-9])_([A-Za-z0-9])/) {
            let (a, b) = (m.output.1, m.output.2)
            return [[source.replacingCharacters(in: m.range, with: "_{\(a)_\(b)}"),
                     source.replacingCharacters(in: m.range, with: "_{\(a)\(b)}")]]
        }
        if error.contains("Undefined control sequence"), let name = undefinedCommand(in: error) {
            let letters = name.dropFirst()
            let pairs: [[String]] = (1...2).compactMap { tail in
                guard letters.count - tail >= 2 else { return nil }
                let head = "\\" + letters.dropLast(tail), rest = letters.suffix(tail)
                let glued = try! Regex(NSRegularExpression.escapedPattern(for: name) + "(?![A-Za-z])")
                return [source.replacing(glued, with: "\(head) \(rest)"), source.replacing(glued, with: head)]
            }
            return pairs.isEmpty ? nil : pairs
        }
        return nil
    }

    #if canImport(FoundationModels)
    // the same answer every time, so there is nothing to retry
    @available(macOS 26, *)
    private static var greedy: GenerationOptions {
        // samplingMode arrived with the macOS 27 SDK (back-deployed to 26) and deprecates
        // sampling; Swift 6.4 ships with that SDK. Keep sampling while 26 SDKs build Hbar.
        #if compiler(>=6.4)
        GenerationOptions(samplingMode: .greedy, maximumResponseTokens: 1024)
        #else
        GenerationOptions(sampling: .greedy, maximumResponseTokens: 1024)
        #endif
    }
    #endif

    static func prompt(source: String, error: String, packages: [String]) -> String {
        "Formula:\n\(source)\nPackages: \(packages.isEmpty ? "none" : packages.joined(separator: ", "))\nError:\n\(clean(error))"
    }

    /// The packages a preamble loads, in order, comments skipped (`% \usepackage{x}` loads nothing).
    static func packages(in preamble: String) -> [String] {
        var text = preamble as NSString
        for (range, kind) in LaTeXSyntax.tokens(in: preamble).reversed() where kind == .comment {
            text = text.replacingCharacters(in: range, with: "") as NSString
        }
        var names: [String] = []
        for m in (text as String).matches(of: /\\(?:usepackage|RequirePackage)\s*(?:\[[^\]]*\])?\s*\{([^}]*)\}/) {
            for name in m.1.split(separator: ",") {
                let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !n.isEmpty, !names.contains(n) { names.append(n) }
            }
        }
        return names
    }

    /// TeX quotes the template around the source (`\begin{preview}$\displaystyle`) and counts lines
    /// from the top of the wrapped document; the model copied the template into an answer once.
    /// Keeps the author's text only.
    static func clean(_ summary: String) -> String {
        summary.components(separatedBy: "\n").map { line in
            let line = line.replacing(/\son input line \d+/, with: "")
                .replacing(/^[^\s:]+\.tex:\d+:\s*/, with: "! ")
            guard let context = line.wholeMatch(of: /l\.\d+\s*(.*)/)?.1 else { return line }
            var near = String(context)
            // the context may be cut on the left ("...review}$\displaystyle x")
            if near.hasPrefix("\\begin{preview}") || near.hasPrefix("..."), let end = near.firstRange(of: "}$") {
                near = String(near[end.upperBound...]).replacing(/^\\displaystyle ?/, with: "")
            } else if near.hasPrefix("\\begin{preview}") { // text mode: no $ after it
                near = String(near.dropFirst("\\begin{preview}".count))
            }
            near = near.replacing(/^\\begin\{aligned\}/, with: "").replacing("$\\end{preview}", with: "")
                .trimmingCharacters(in: .whitespaces)
            return near.isEmpty ? "at the end of the formula" : "near: \(near)"
        }.joined(separator: "\n")
    }

    /// The repairs in a reply: split at lines reading OR, each unwrapped, duplicates dropped,
    /// at most two (the instructions ask for two at most).
    static func answers(from reply: String) -> [String] {
        var parts: [String] = [], current: [String] = []
        for line in reply.components(separatedBy: "\n") {
            if line.trimmingCharacters(in: .whitespaces).uppercased() == "OR" {
                parts.append(current.joined(separator: "\n")); current = []
            } else {
                current.append(line)
            }
        }
        parts.append(current.joined(separator: "\n"))
        var seen: [String] = []
        for part in parts.map(answer(from:)) where !part.isEmpty && !seen.contains(part) { seen.append(part) }
        return Array(seen.prefix(2))
    }

    /// The body alone, should the model wrap it after all (a code fence, "Answer:", dollars).
    static func answer(from reply: String) -> String {
        var s = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if let fenced = s.wholeMatch(of: /```[A-Za-z]*\n?([\s\S]*?)\n?```/) { s = String(fenced.1) }
        s = s.replacing(/^Answer:\s*/, with: "")
        for (open, close) in [("$$", "$$"), ("\\[", "\\]"), ("\\(", "\\)"), ("$", "$")]
        where s.count > open.count + close.count && s.hasPrefix(open) && s.hasSuffix(close) {
            s = String(s.dropFirst(open.count).dropLast(close.count))
            break
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Scored on cases outside these examples (experiments/repair, local): 37 of 45 right, 2 of
    /// them compile but wrong; one paragraph without rules, examples or packages: 23 of 37
    /// right, 5 compile but wrong. About 970 tokens of 8192.
    static let instructions = #"""
        You repair LaTeX math that fails to compile. You receive the body of a display formula (it is already inside math mode), the packages loaded, and the compiler's error. Reply with the repaired body only: no explanation, no code fence, no surrounding $, $$, \[ or \(.

        Rules:
        1. Change only what causes the error. Keep every other character, term and command as written. Never drop a term, never add one.
        2. Missing closing brace: add it where the group obviously ends. Extra closing brace: remove it.
        3. Mismatched or unclosed environment: make \begin and \end agree, keeping the \begin name; add a missing \end at the end.
        4. \left and \right come in pairs: add the missing partner; never remove the one that is there.
        5. Misspelled command: replace it with the standard command it was meant to be, and nothing fancier (\frac stays \frac, not \dfrac).
        6. Unicode math characters: replace each with its LaTeX command (α -> \alpha, ≤ -> \leq, ∞ -> \infty, ² -> ^2, √x -> \sqrt{x}, ⟨ -> \langle). Words with accents go in \text{...}.
        7. Delimiters pasted with the formula ($...$, $$...$$, \[...\], \(...\)) are removed.
        8. The Packages line lists what the preamble loads; every command those packages define exists. For instance physics defines \ket, \bra, \vb, \abs, \norm, \dv, \pdv, \expval, \comm and \qty: when physics is listed, keep these commands exactly as written and only fix the error. A command whose package is not listed is rewritten with commands that exist: \R -> \mathbb{R}, \ket{x} -> |x\rangle.

        Examples:

        Formula:
        \int_a^b g(t)\,dt = G(b) - G(a
        Packages: amsmath, amssymb
        Error:
        ! Missing ) inserted.
        Answer:
        \int_a^b g(t)\,dt = G(b) - G(a)

        Formula:
        \vec{v} = \begin{bmatrix} v_1 \\ v_2 \end{pmatrix}
        Packages: amsmath, amssymb
        Error:
        ! LaTeX Error: \begin{bmatrix} ended by \end{pmatrix}.
        Answer:
        \vec{v} = \begin{bmatrix} v_1 \\ v_2 \end{bmatrix}

        Formula:
        \Big| \frac{x}{y} \right|
        Packages: amsmath, amssymb
        Error:
        ! Extra \right.
        Answer:
        \left| \frac{x}{y} \right|

        Formula:
        \sigam^2 = \langle x^2 \rangle - \langle x \rangle^2
        Packages: amsmath, amssymb
        Error:
        ! Undefined control sequence.
        near: \sigam
        Answer:
        \sigma^2 = \langle x^2 \rangle - \langle x \rangle^2

        Formula:
        λ_max ≥ 0 pour tout état
        Packages: amsmath, amssymb
        Error:
        ! LaTeX Error: Unicode character λ (U+03BB)
        Answer:
        \lambda_{\max} \geq 0 \text{ pour tout état}

        Formula:
        \(F = ma\)
        Packages: amsmath, amssymb
        Error:
        ! LaTeX Error: Bad math environment delimiter.
        Answer:
        F = ma

        Formula:
        \bra{\phi}\ket{\psi
        Packages: amsmath, physics
        Error:
        ! File ended while scanning use of \ket.
        Answer:
        \bra{\phi}\ket{\psi}

        Formula:
        \norm{\vb{v}
        Packages: amsmath, amssymb, physics
        Error:
        ! File ended while scanning use of \norm.
        Answer:
        \norm{\vb{v}}

        Formula:
        \Z^n \subset \mathbb{R}^n
        Packages: amsmath
        Error:
        ! Undefined control sequence.
        near: \Z
        Answer:
        \mathbb{Z}^n \subset \mathbb{R}^n
        """#
}
