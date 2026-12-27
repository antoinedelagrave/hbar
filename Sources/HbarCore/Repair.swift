import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Repair of a source TeX rejects, offered only where Apple Intelligence runs. Rules first: what
/// has one right answer (a pasted environment, numbering, references, pasted delimiters) or
/// exactly two (`a_i_j`) is fixed without the model, so nothing is invented. Then the on-device
/// Apple Foundation Model (macOS 26+, every mode), from the person's source, with a glued
/// command's other reading (`\betaa`) behind its answer. Every proposal is rendered and offered
/// only if it compiles; compiling is not being right, so front ends show it for the person to
/// accept.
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
            // prefix and suffix, not a regex: `\s*([\s\S]*?)\s*` was cubic on a run of blanks
            let (open, close) = ("\\begin{aligned}", "\\end{aligned}")
            guard a.count >= open.count + close.count, a.hasPrefix(open), a.hasSuffix(close) else { return a }
            return a.dropFirst(open.count).dropLast(close.count).trimmingCharacters(in: .whitespacesAndNewlines)
        case .text:
            guard a.hasPrefix("\\text{"), a.hasSuffix("}") else { return a }
            return String(a.dropFirst(6).dropLast())
        }
    }

    /// Whether the on-device model can run, and if not why (the AI settings pane says so).
    public enum Availability: Sendable {
        case ready, needsNewerMacOS, notEligible, turnedOff, notReady, unavailable
    }

    public static var availability: Availability {
        #if canImport(FoundationModels)
        guard #available(macOS 26, *) else { return .needsNewerMacOS }
        switch SystemLanguageModel.default.availability {
        case .available: return .ready
        case .unavailable(.deviceNotEligible): return .notEligible
        case .unavailable(.appleIntelligenceNotEnabled): return .turnedOff
        case .unavailable(.modelNotReady): return .notReady
        case .unavailable: return .unavailable
        }
        #else
        return .needsNewerMacOS
        #endif
    }

    /// The on-device model's name as the system gives it ("AFM 3 Core Advanced" on this Mac,
    /// macOS 27); nil when the model cannot run, or before macOS 27, which has no name for it.
    public static var modelName: String? {
        // `variant` is in the macOS 27 SDK, which Swift 6.4 ships with (as for samplingMode)
        #if canImport(FoundationModels) && compiler(>=6.4)
        if #available(macOS 27, *), availability == .ready { return SystemLanguageModel.default.variant.displayName }
        #endif
        return nil
    }

    /// Why the model cannot run here, in words for the person; nil when it is ready.
    public static var unavailableReason: String? {
        switch availability {
        case .ready: nil
        case .needsNewerMacOS: "AI repair needs macOS 26 or later."
        case .notEligible: "This Mac does not support Apple Intelligence."
        case .turnedOff: "Apple Intelligence is turned off."
        case .notReady: "The Apple Intelligence model is not ready yet."
        case .unavailable: "Apple Intelligence is unavailable."
        }
    }

    /// Something can be tried: the error is TeX's, about the source, and Apple Intelligence can
    /// run. Without it nothing is offered, rules included: the feature is the AI's.
    public static func canTry(_ eq: Equation, error: TeXError) -> Bool {
        error.fromLog && unavailableReason == nil
    }

    /// Repairs that compile, likelier first: one, two when the source reads two ways, or none.
    public static func propose(for eq: Equation, error: TeXError, options: CompileOptions = CompileOptions()) async throws -> [Proposal] {
        // rules, a few rounds: unwrapping an environment can uncover a \tag error, and each
        // round substitutes one missing package's command (6: ceiling of distinct ones per source)
        var current = eq, failure = error
        // where the readings and the model start: the person's source, or what unwrapping and
        // substitutes alone made of it (one right answer each), never the output of a rule that
        // guesses
        var start = (eq: eq, error: error), certainOnly = true
        for _ in 0..<6 {
            let certain = unwrap(current.source, mode: current.mode, error: failure.summary) ?? substitute(current.source, error: failure.summary)
            guard let fixed = certain ?? ruleFix(current.source, mode: current.mode, error: failure.summary), fixed != current.source else { break }
            current.source = fixed
            guard let next = try await self.failure(of: current, options: options) else { return [Proposal(equation: current, byModel: false)] }
            failure = next
            certainOnly = certainOnly && certain != nil
            if certainOnly { start = (current, failure) }
            try Task.checkCancellation()
        }
        let (eq, error) = start
        let pairs = readingCandidates(eq.source, error: error.summary)
        // a double subscript reads exactly two ways: by rule, both kept
        if error.summary.contains("Double subscript"), let pair = pairs?.first {
            var readings: [Proposal] = []
            for source in pair {
                var e = eq
                e.source = source
                if try await self.failure(of: e, options: options) == nil { readings.append(Proposal(equation: e, byModel: false)) }
            }
            // the first reading keeps every letter; without it the pair is wrong
            if readings.first?.equation.source == pair.first { return readings }
            try Task.checkCancellation()
        }
        // the model, then the other reading of a glued command (\betaa: \beta a, then \beta) when
        // its answer is the first one
        let answer = try await askModel(eq, error: error, options: options)
        if let first = answer.first, let pair = pairs?.first(where: { $0.first == first.equation.source }), pair.count > 1 {
            var other = eq
            other.source = pair[1]
            if try await self.failure(of: other, options: options) == nil { return answer + [Proposal(equation: other, byModel: false)] }
        }
        if !answer.isEmpty { return answer }
        // nothing from the model that compiles: a misspelt command's nearest known commands, two
        // at most, from the likeliest group with one that compiles (6 renders at most). After
        // the model, not before: one edit also turns names that are no typo into commands that
        // compile (\sgn -> \sin, where the model wrote \operatorname{sgn})
        if let groups = misspellings(eq.source, error: error.summary) {
            var renders = 0
            for group in groups where renders < 6 {
                var found: [Proposal] = []
                for source in group where found.count < 2 && renders < 6 {
                    var e = eq
                    e.source = source
                    renders += 1
                    if try await self.failure(of: e, options: options) == nil { found.append(Proposal(equation: e, byModel: false)) }
                }
                if !found.isEmpty { return found }
                try Task.checkCancellation()
            }
        }
        return []
    }

    /// The span a repair wrote, in `new`'s UTF-16 offsets (NSTextView's ranges): `new` minus the
    /// longest common prefix and suffix, which do not overlap (aa -> aaa wrote one a, at 2).
    /// Empty when the repair only deleted.
    public static func changedRange(from old: String, to new: String) -> NSRange {
        let a = Array(old.utf16), b = Array(new.utf16)
        var prefix = 0
        while prefix < min(a.count, b.count), a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < min(a.count, b.count) - prefix, a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }
        return NSRange(location: prefix, length: b.count - prefix - suffix)
    }

    /// The source without the references TeX could not resolve, if that compiles; nil when
    /// cancelled too.
    public static func withoutReferences(_ eq: Equation, keys: [String], options: CompileOptions = CompileOptions()) async -> Proposal? {
        var e = eq
        e.source = removingReferences(eq.source, keys: Set(keys))
        guard e.source != eq.source else { return nil }
        do {
            guard try await failure(of: e, options: options) == nil else { return nil }
        } catch {
            return nil
        }
        return Proposal(equation: e, byModel: false)
    }

    /// TeX's error for `eq`, nil when it compiles. A cancelled repair (an edit) kills the render
    /// and throws CancellationError: a stopped render is no answer about the source.
    private static func failure(of eq: Equation, options: CompileOptions) async throws -> TeXError? {
        let stop = RenderStop()
        return try await withTaskCancellationHandler {
            try await Task.detached {
                do { _ = try render(eq, options: options, stop: stop); return nil }
                catch let cancelled as CancellationError { throw cancelled }
                catch { return error as? TeXError ?? TeXError(summary: "\(error)", log: "") }
            }.value
        } onCancel: { stop.stop() }
    }

    private static func askModel(_ eq: Equation, error: TeXError, options: CompileOptions) async throws -> [Proposal] {
        #if canImport(FoundationModels)
        guard #available(macOS 26, *), unavailableReason == nil else { return [] }
        let session = LanguageModelSession(instructions: instructions)
        // the preamble decides which commands exist: \ket is right under physics, not without it
        let loaded = packages(in: eq.preamble + "\n" + ((try? options.fontPreamble()) ?? ""))
        let reply = try await session.respond(to: prompt(source: framed(eq.source, mode: eq.mode), error: error.summary, packages: loaded), options: greedy)
        var proposals: [Proposal] = []
        // one answer: two readings come from rules only, the model is not asked for them. At least
        // half the source's length: rule 1 keeps every term, and given a 150-row align the model
        // once answered with a worked example instead (since removed), which compiled
        if let answer = answers(from: reply.content).first, case let source = unframed(answer, mode: eq.mode), source != eq.source,
           source.count * 2 >= eq.source.count {
            try Task.checkCancellation()
            var fixed = eq
            fixed.source = source
            if try await failure(of: fixed, options: options) == nil { proposals.append(Proposal(equation: fixed, byModel: true)) }
        }
        try Task.checkCancellation()
        return proposals
        #else
        return []
        #endif
    }

    // MARK: rules

    static let displayEnvironments = "equation|align|gather|multline|flalign|alignat|eqnarray|displaymath"
    // computed: a Regex is not Sendable, so it cannot be a stored static. Removed through
    // `removing`, which also takes the spaces before each, so no double space is left
    static var numbering: Regex<Substring> { /\\(?:label|tag\*?)\s*\{[^{}]*\}|\\(?:nonumber|notag)(?![A-Za-z])/ }
    /// Reference and citation commands (\href, a link, is neither). Atomic: a name is a whole
    /// run of letters anyway, and backtracking through every `cite` in `\citecite...` was quadratic
    static let referenceNames = "(?:eq|page|auto|name|c|C|v|V|cpage|Cpage)?ref|(?>[A-Za-z]*cite[A-Za-z]*)"
    // every bracket class excludes its opener too, here and in `packages`: an unclosed `[` or `{`
    // then stops at the next one instead of scanning to the end for each (quadratic)
    static var reference: Regex<(Substring, Substring, Substring)> {
        try! Regex(#"~?\\("# + referenceNames + #")\*?(?:\[[^\[\]]*\]){0,2}\{([^{}]*)\}"#, as: (Substring, Substring, Substring).self)
    }

    /// `source` without `ranges` (in order, not overlapping) and without the spaces and tabs
    /// just before each, so a removal leaves no double space. Not a leading `[ \t]*` in the
    /// patterns: every start inside a run of blanks rescanned the run (40,000 spaces before a
    /// non-matching `x \tag{1}`: 80 s), and Swift Regex has no lookbehind to prevent it.
    static func removing(_ ranges: [Range<String.Index>], from source: String) -> String {
        // scalars, not Characters: `out.last` re-walked a long grapheme cluster (a run of
        // combining marks) back to its start after every match
        var out = String.UnicodeScalarView(), last = source.startIndex
        for r in ranges {
            out += source.unicodeScalars[last..<r.lowerBound]
            while let c = out.last, c == " " || c == "\t" { out.removeLast() }
            last = r.upperBound
        }
        out += source.unicodeScalars[last...]
        return String(out)
    }

    /// Delimiters or a display environment pasted with the formula, removed: the fixes with one
    /// right answer, which `propose` hands on to the readings and the model. Nil when neither.
    static func unwrap(_ source: String, mode: Mode, error: String) -> String? {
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
            let inner = String(content)
            var body = removing(inner.matches(of: numbering).map(\.range), from: inner).trimmingCharacters(in: .whitespacesAndNewlines)
            if mode != .align, body.contains("&") || body.contains("\\\\") {
                let wrapper = name.hasPrefix("gather") || name.hasPrefix("multline") ? "gathered" : "aligned"
                body = "\\begin{\(wrapper)} \(body) \\end{\(wrapper)}"
            }
            return source.replacingCharacters(in: range, with: body)
        }
        return nil
    }

    /// One mechanical fix for the error, or nil when no rule applies.
    static func ruleFix(_ source: String, mode: Mode, error: String) -> String? {
        if let unwrapped = unwrap(source, mode: mode, error: error) { return unwrapped }
        // numbering: nothing is numbered in a formula on its own
        if error.contains("\\tag") || error.contains("\\label") || error.contains("\\nonumber") || error.contains("\\notag"),
           source.contains(numbering) {
            return removing(source.matches(of: numbering).map(\.range), from: source)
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
            let fixed = removing(source.matches(of: reference).filter { $0.output.1 == name.dropFirst() }.map(\.range), from: source)
            return fixed != source ? fixed : nil
        }
        // a command from a package that is not loaded: its standard equivalent
        if let fixed = substitute(source, error: error) { return fixed }
        // & # _ in text are characters, not TeX's
        if error.contains("Misplaced alignment tab character &") || error.contains("macro parameter character #")
            || error.contains("Missing $ inserted"), let fixed = escapingTextSpecials(source, mode: mode) {
            return fixed
        }
        return nil
    }

    /// Commands of packages Hbar's default preamble does not load, with what the loaded ones
    /// write instead; #1 is the command's one brace argument.
    static let substitutes: [String: String] = [
        "bm": #"\boldsymbol"#, "mathscr": #"\mathcal"#, "url": #"\texttt{#1}"#,
        "Tr": #"\mathrm{Tr}"#, "tr": #"\mathrm{tr}"#, "coloneqq": #"\mathrel{:}="#, "eqqcolon": #"\mathrel{=}:"#,
        "R": #"\mathbb{R}"#, "N": #"\mathbb{N}"#, "Z": #"\mathbb{Z}"#, "Q": #"\mathbb{Q}"#, "C": #"\mathbb{C}"#,
        "ket": #"|#1\rangle"#, "bra": #"\langle #1|"#, "abs": #"|#1|"#, "norm": #"\|#1\|"#,
    ]

    /// The undefined command TeX names, replaced from `substitutes`; nil when it is not there.
    static func substitute(_ source: String, error: String) -> String? {
        guard error.contains("Undefined control sequence"), let name = undefinedCommand(in: error),
              let fixed = substituting(name, in: source), fixed != source else { return nil }
        return fixed
    }

    /// Characters TeX reads as its own, written so that text prints them.
    static func textEscaped(_ s: ArraySlice<Character>) -> String {
        var out = ""
        for c in s {
            switch c {
            case "~": out += #"\textasciitilde{}"#
            case "_", "#", "%", "&", "$": out += "\\" + String(c)
            default: out.append(c)
            }
        }
        return out
    }

    /// Every `\name` (not a longer command) replaced from `substitutes`, or by `template` when
    /// given; nil when there is neither. An occurrence of a #1 template without a brace argument
    /// is left as written. Linear: the braces are matched once, not searched from each occurrence.
    static func substituting(_ name: String, in source: String, with template: String? = nil) -> String? {
        guard let template = template ?? substitutes[String(name.dropFirst())] else { return nil }
        let s = Array(source)
        var closing: [Int: Int] = [:], open: [Int] = [], i = 0
        while i < s.count {
            switch s[i] {
            case "\\": i += 1
            case "{": open.append(i)
            case "}": if let o = open.popLast() { closing[o] = i }
            default: break
            }
            i += 1
        }
        let letters = Array(name.dropFirst())
        var out = "", k = 0
        while k < s.count {
            let end = k + 1 + letters.count
            if s[k] == "\\", end <= s.count, Array(s[k + 1..<end]) == letters, end == s.count || !s[end].isLetter {
                if !template.contains("#1") { out += template; k = end; continue }
                var a = end
                while a < s.count, s[a].isWhitespace { a += 1 }
                if a < s.count, s[a] == "{", let close = closing[a] {
                    // \url reads its argument as written; \texttt does not
                    let argument = name == #"\url"# ? textEscaped(s[a + 1..<close]) : String(s[a + 1..<close])
                    out += template.replacingOccurrences(of: "#1", with: argument)
                    k = close + 1
                    continue
                }
            }
            // a backslash and the character it escapes go together: \\R is a break, then R
            if s[k] == "\\", k + 1 < s.count, !s[k + 1].isLetter { out.append(s[k]); out.append(s[k + 1]); k += 2; continue }
            out.append(s[k])
            k += 1
        }
        return out
    }

    /// Commands the default preamble defines, commonest first: the misspelling rule's candidates.
    static let knownCommands = """
        frac alpha beta gamma delta lambda mu sigma pi theta omega phi psi epsilon rho tau eta nu xi chi zeta kappa
        iota varepsilon varphi vartheta Delta Gamma Lambda Sigma Omega Phi Psi Theta Pi Xi Upsilon upsilon varrho
        varsigma varpi sum int sqrt partial infty nabla cdot times left right leq geq neq approx equiv sim propto
        pm mp in notin subset subseteq supset supseteq cup cap emptyset forall exists to rightarrow leftarrow
        Rightarrow Leftarrow leftrightarrow Leftrightarrow implies iff mapsto langle rangle ldots cdots dots vdots
        ddots mathbb mathcal mathrm mathbf boldsymbol text hat bar vec tilde dot ddot overline underline widehat
        widetilde sin cos tan log ln exp lim max min sup inf det dim ker arg deg sinh cosh tanh arcsin arccos
        arctan sec csc cot binom prod oint iint iiint bigcup bigcap quad qquad hbar ell Re Im aleph prime circ
        bullet star dagger perp parallel angle wedge vee oplus otimes odot neg lnot land lor setminus mid
        lvert rvert lVert rVert vert Vert lfloor rfloor lceil rceil big Big bigg Bigg operatorname mathit
        mathsf mathtt displaystyle textstyle simeq cong ll gg prec succ preceq succeq le ge ne div ast
        uparrow downarrow updownarrow longrightarrow longleftarrow Longrightarrow longmapsto hookrightarrow
        overrightarrow overbrace underbrace stackrel overset underset dfrac tfrac cfrac pmod bmod
        triangle square Box diamond flat sharp natural top bot vdash models varnothing complement
        """.split(whereSeparator: \.isWhitespace).map(String.init)
    /// Those of them that take an argument: a candidate followed by none (`\dot,`) is not one.
    static let takesArgument: Set<String> = ["frac", "sqrt", "mathbb", "mathcal", "mathrm", "mathbf", "boldsymbol",
        "text", "hat", "bar", "vec", "tilde", "dot", "ddot", "overline", "underline", "widehat", "widetilde",
        "binom", "operatorname", "mathit", "mathsf", "mathtt", "overrightarrow", "overbrace", "underbrace",
        "stackrel", "overset", "underset", "dfrac", "tfrac", "cfrac", "pmod"]

    /// The undefined command's nearest known commands, as repaired sources grouped by how likely
    /// they are: a swap of two letters, then a missing letter, an extra one, a wrong one (one
    /// edit; two for names of six letters or more, after all one-edit groups), each group
    /// commonest first. An extra letter at the end is a command glued to a letter: \beta a, then
    /// \beta. Nil when the error is not an undefined command or nothing is near.
    static func misspellings(_ source: String, error: String) -> [[String]]? {
        guard error.contains("Undefined control sequence"), let name = undefinedCommand(in: error) else { return nil }
        let typed = Array(name.dropFirst())
        // a package's command (\ket\psi) is no typo; one edit changes half of a name of one or
        // two letters (\RR -> \Re, \dv -> \div)
        guard substitutes[String(typed)] == nil, typed.count >= 3 else { return nil }
        let limit = typed.count >= 6 ? 2 : 1
        // what follows the command itself (not a longer one, not in a comment): one that needs
        // an argument and has none is not it. Linear: one pass, the name compared in place
        let s = Array(source)
        var after: Character?, k = 0
        scan: while k < s.count {
            switch s[k] {
            case "%": while k < s.count, s[k] != "\n" { k += 1 }
            case "\\":
                let end = k + 1 + typed.count
                if end <= s.count, s[k + 1..<end].elementsEqual(typed), end == s.count || !s[end].isLetter {
                    after = s[end...].first { !$0.isWhitespace }
                    break scan
                }
                k += 1 // the escaped character goes with its backslash (\\, \%)
            default: break
            }
            k += 1
        }
        let bare = after.map { ",.;:)]}&".contains($0) } ?? true
        var near: [(group: [Int], frequency: Int, name: String)] = []
        for (frequency, known) in knownCommands.enumerated() {
            let k = Array(known)
            guard abs(k.count - typed.count) <= limit, k != typed, !(bare && takesArgument.contains(known)) else { continue }
            let d = editDistance(typed, k)
            guard d <= limit else { continue }
            // 0 swap, 1 missing letter, 2 extra letter, 3 wrong letter
            let kind = d > 1 ? 0 : k.count > typed.count ? 1 : k.count < typed.count ? 2 : k.sorted() == typed.sorted() ? 0 : 3
            // one wrong letter in three is another command (\sgn -> \sin), not a typo
            if kind == 3, typed.count < 4 { continue }
            near.append(([d, kind], frequency, known))
        }
        guard !near.isEmpty else { return nil }
        let order = Array(Set(near.map(\.group))).sorted { $0.lexicographicallyPrecedes($1) }
        return order.map { group in
            near.filter { $0.group == group }.sorted { $0.frequency < $1.frequency }.flatMap { candidate -> [String] in
                let known = candidate.name
                // glued: the extra letter is the next symbol, unless the command takes an
                // argument (\mathbbm{1} is \mathbb{1}: \mathbb m{1} would make m the argument)
                if group == [1, 2], typed.starts(with: known), !takesArgument.contains(known) {
                    let rest = String(typed.dropFirst(known.count))
                    return [#"\\#(known) \#(rest)"#, #"\\#(known)"#].compactMap { substituting(name, in: source, with: $0) }
                }
                return [substituting(name, in: source, with: #"\\#(known)"#)].compactMap { $0 }
            }
        }
    }

    /// Edits between two short names: insertions, deletions, substitutions, swaps of neighbours.
    static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }
        for j in 0...b.count { d[0][j] = j }
        for i in stride(from: 1, through: a.count, by: 1) {
            for j in stride(from: 1, through: b.count, by: 1) {
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
            }
        }
        return d[a.count][b.count]
    }

    /// The source with & and # escaped wherever TeX reads text (prose in text mode, the argument
    /// of \text and its kin, outside any $...$ inside them), and _ there too when it ends a word
    /// of two letters or more (run_02, max_iter: x_1, a_ij read as math left undelimited). Left
    /// as written: comments, \verb, keys and file names (\ref{sec_intro}), and environments whose
    /// & is TeX's (a tabular, an align* in prose). Nil when there is nothing to escape.
    static func escapingTextSpecials(_ source: String, mode: Mode) -> String? {
        let textCommands: Set<String> = ["text", "textrm", "textit", "textbf", "textsf", "texttt", "textup",
                                         "textnormal", "mbox", "hbox", "emph", "intertext", "shortintertext"]
        let keyCommands: Set<String> = ["label", "ref", "eqref", "pageref", "autoref", "cref", "Cref", "cite", "citep", "citet",
                                        "nocite", "includegraphics", "input", "include", "href", "url", "color", "textcolor"]
        let alignmentEnvironments: Set<String> = ["tabular", "tabularx", "array", "align", "alignat", "flalign", "gather",
                                                  "multline", "equation", "eqnarray", "displaymath", "math"]
        let s = Array(source)
        // each frame: whether TeX reads text in it, and what closes it
        var frames: [(text: Bool, closer: String)] = [(mode == .text, "")]
        var textArgument = false, keyArgument = false, escapes: [Int] = []
        func word(_ range: StrideTo<Int>) -> Int { range.prefix { s[$0].isLetter || s[$0].isNumber }.count }
        var i = 0
        while i < s.count {
            let text = frames.last!.text, c = s[i]
            if c == "%" { // a comment, to the end of its line
                while i < s.count, s[i] != "\n" { i += 1 }
                continue
            }
            if c == "\\", i + 1 < s.count {
                if s[i + 1].isLetter {
                    var j = i + 1
                    while j < s.count, s[j].isLetter { j += 1 }
                    let command = String(s[i + 1..<j])
                    if command == "verb", j < s.count { // \verb|...|: as written
                        let delimiter = s[j]
                        j += 1
                        while j < s.count, s[j] != delimiter { j += 1 }
                        i = j + 1
                        continue
                    }
                    if command == "begin" || command == "end", j < s.count, s[j] == "{" {
                        var e = j + 1
                        while e < s.count, s[e].isLetter { e += 1 }
                        let environment = String(s[j + 1..<e])
                        if e < s.count, s[e] == "*" { e += 1 }
                        if e < s.count, s[e] == "}", alignmentEnvironments.contains(environment) {
                            let closer = #"\end{"# + String(s[j + 1..<e]) + "}"
                            if command == "begin" { frames.append((false, closer)) }
                            else if frames.last!.closer == closer { frames.removeLast() }
                            i = e + 1
                            continue
                        }
                    }
                    textArgument = textCommands.contains(command)
                    keyArgument = keyCommands.contains(command)
                    i = j
                    continue
                }
                let pair = String(s[i...i + 1])
                if text, pair == #"\("# || pair == #"\["# { frames.append((false, pair == #"\("# ? #"\)"# : #"\]"#)) }
                else if frames.last!.closer == pair { frames.removeLast() }
                i += 2
                continue
            }
            // a key command's optional argument ([width=2cm]) comes before its key
            if keyArgument, c == "[" {
                while i < s.count, s[i] != "]" { i += 1 }
                i += 1
                continue
            }
            switch c {
            case "{": frames.append((textArgument || (text && !keyArgument), "}"))
            case "}": if frames.count > 1, frames.last!.closer == "}" { frames.removeLast() }
            case "$":
                let double = i + 1 < s.count && s[i + 1] == "$"
                if text { frames.append((false, double ? "$$" : "$")) }
                else if frames.last!.closer == (double ? "$$" : "$") { frames.removeLast() }
                if double { i += 1 }
            case "&", "#": if text { escapes.append(i) }
            case "_":
                let left = word(stride(from: i - 1, to: -1, by: -1)), right = word(stride(from: i + 1, to: s.count, by: 1))
                if text, left >= 2, right > 0 { escapes.append(i) }
            default: break
            }
            if !c.isWhitespace { textArgument = false; keyArgument = false }
            i += 1
        }
        guard !escapes.isEmpty else { return nil }
        var out = "", next = 0
        for (k, c) in s.enumerated() {
            if next < escapes.count, escapes[next] == k { out.append("\\"); next += 1 }
            out.append(c)
        }
        return out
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
        removing(source.matches(of: reference).filter { m in
            m.output.2.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.allSatisfy(keys.contains)
        }.map(\.range), from: source)
    }

    /// The command TeX could not find: the last control word of the error's context line.
    static func undefinedCommand(in error: String) -> String? {
        guard let line = error.components(separatedBy: "\n").last(where: { $0.hasPrefix("l.") }),
              let m = line.trimmingCharacters(in: .whitespaces).firstMatch(of: /(\\[A-Za-z]+)$/) else { return nil }
        return String(m.1)
    }

    /// Pairs of readings, each pair likelier first, for errors that read exactly two ways:
    /// a double subscript (a_i_j: a_{i_j} or a_{ij}) and a command glued to letters (\betaa:
    /// \beta a or \beta, tried for one or two trailing letters). Nil when neither applies. A
    /// misspelling whose prefix is a command splits too (\inft: \in ft), so `propose` uses a
    /// glued command's pair only behind the model's answer.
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
    // the same answer every time, so there is nothing to retry. No maximumResponseTokens: a cap
    // cut long answers short and the cut still compiled (a 90-row align came back with 56 rows);
    // without one, an answer too long for the context fails with the context error
    @available(macOS 26, *)
    private static var greedy: GenerationOptions {
        // samplingMode arrived with the macOS 27 SDK (back-deployed to 26) and deprecates
        // sampling; Swift 6.4 ships with that SDK. Keep sampling while 26 SDKs build Hbar.
        #if compiler(>=6.4)
        GenerationOptions(samplingMode: .greedy)
        #else
        GenerationOptions(sampling: .greedy)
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
        // one \s* before the brace: two around an optional group re-split every run of blanks
        for m in (text as String).matches(of: /\\(?:usepackage|RequirePackage)\s*(?:\[[^\[\]]*\]\s*)?\{([^{}]*)\}/) {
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

    /// Scored through `hbar repair` (experiments/repair, local): 57 of 63 right, 2 of them compile
    /// but wrong, 4 with no repair. One paragraph without rules or examples: 48 of 61, 5 wrong;
    /// rules without examples: 49 of 61, 4 wrong. A worked example's content leaks into long
    /// sources (a \sigam example turned `\alpah` into `\sigma` from 10 rows on): keep examples
    /// free of anything a long source could borrow. About 850 tokens of 8192.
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
