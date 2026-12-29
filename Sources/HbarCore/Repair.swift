import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Repair of a source TeX rejects, offered only where Apple Intelligence runs. Rules first, so
/// nothing is invented: pasted delimiters and environments, numbering, references, commands of
/// packages not loaded, & # _ in text, the two readings of `a_i_j`. Then the on-device Apple
/// Foundation Model (macOS 26+, every mode), from the person's source or what the rules with one
/// right answer (unwraps, substitutes) made of it, with a glued command's other reading
/// (`\betaa`) behind its answer. Every proposal is rendered and offered
/// only if it compiles; compiling is not being right, so front ends show it for the person to
/// accept.
public enum Repair {
    public struct Proposal: Equatable, Sendable {
        public let equation: Equation
        /// Written by Apple Intelligence rather than by a rule: front ends say so.
        public let byModel: Bool
        /// The repaired equation as rendered by the check that it compiles, when kept (the
        /// rules' repair: the error box shows it typeset).
        public var pdf: Data? = nil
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
        try await propose(for: eq, error: error, options: options, model: true)
    }

    /// The rules' repair alone, when they find one that compiles: what `propose` returns first
    /// without asking the model or guessing, so it can be shown before anyone asks.
    public static func ruleRepair(for eq: Equation, error: TeXError, options: CompileOptions = CompileOptions()) async throws -> Proposal? {
        try await ruleRounds(eq, error: error, options: options).fixed
    }

    /// The rules, a few rounds: unwrapping an environment can uncover a \tag error, and each
    /// round substitutes one missing package's command (6: a cap on TeX runs). `fixed`: a source
    /// that compiles. `start`: where the readings and the model start: the person's source, or
    /// what unwrapping and substitutes alone made of it (one right answer each), never the output
    /// of a rule that guesses.
    private static func ruleRounds(_ eq: Equation, error: TeXError, options: CompileOptions) async throws -> (fixed: Proposal?, start: (eq: Equation, error: TeXError)) {
        var current = eq, failure = error
        var start = (eq: eq, error: error), certainOnly = true
        for _ in 0..<6 {
            // the command is in a macro's definition: the rules read the macro's name off TeX's
            // line and would rename or replace it; the mistake is in the preamble
            if failure.undefined?.macro != nil { break }
            let certain = unwrap(current.source, mode: current.mode, error: failure.summary) ?? substitute(current.source, error: failure.summary, certainOnly: true)
            guard let fixed = certain ?? ruleFix(current.source, mode: current.mode, error: failure.summary)
                    ?? typoFix(current.source, error: failure.summary, preamble: current.preamble + "\n" + ((try? options.fontPreamble()) ?? "")),
                  fixed != current.source else { break }
            current.source = fixed
            let (pdf, next) = try await compile(current, options: options)
            guard let next else { return (Proposal(equation: current, byModel: false, pdf: pdf), start) }
            failure = next
            certainOnly = certainOnly && certain != nil
            if certainOnly { start = (current, failure) }
            try Task.checkCancellation()
        }
        return (nil, start)
    }

    /// `model: false`: the rules alone, the same on every Mac (the near-miss tests).
    static func propose(for eq: Equation, error: TeXError, options: CompileOptions, model: Bool) async throws -> [Proposal] {
        let rules = try await ruleRounds(eq, error: error, options: options)
        if let fixed = rules.fixed { return [fixed] }
        let (eq, error) = rules.start
        let pairs = readingCandidates(eq.source, error: error.summary)
        // a double subscript and a \right with no \left read exactly two ways: by rule, both kept
        if error.summary.contains("Double subscript") || strayRight(error.summary), let pair = pairs?.first, pair.count > 1 {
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
        let answer = model ? try await askModel(eq, error: error, options: options) : []
        if let first = answer.first, let pair = pairs?.first(where: { $0.first == first.equation.source }), pair.count > 1 {
            var other = eq
            other.source = pair[1]
            if try await self.failure(of: other, options: options) == nil { return answer + [Proposal(equation: other, byModel: false)] }
        }
        // a guess syntax does not decide, after the model's answer: for a stray \right with no
        // guess where its \left went, the removal; for an extra }, the first that closes nothing removed
        let guess = strayRight(error.summary) ? pairs?.first.flatMap { $0.count == 1 ? $0[0] : nil }
            : error.summary.contains("Extra }") ? withoutExtraBrace(eq.source) : nil
        if let guess, !answer.contains(where: { $0.equation.source == guess }) {
            var guessed = eq
            guessed.source = guess
            if try await self.failure(of: guessed, options: options) == nil { return answer + [Proposal(equation: guessed, byModel: false)] }
        }
        return answer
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

    /// `range` of `old` as it reads in `new`, one change apart (changedRange): moved by a change
    /// before it, kept by a change after it, stretched or shrunk by a change touching it
    /// (\betta's span becomes \beta's). Empty when the change removed it all.
    public static func carried(_ range: NSRange, from old: String, to new: String) -> NSRange {
        let written = changedRange(from: old, to: new), removed = changedRange(from: new, to: old)
        let p = written.location, delta = written.length - removed.length
        let o = old as NSString, n = new as NSString
        func letter(_ s: NSString, _ i: Int) -> Bool { i >= 0 && i < s.length && CharacterSet.letters.contains(UnicodeScalar(s.character(at: i)) ?? " ") }
        // an insertion right after the span continuing its name (\epsilo -> \epsilon), or right
        // before it ending in a backslash (& -> \&), belongs to it
        let joins = removed.length == 0 && written.length > 0
            && (p == NSMaxRange(range) && letter(o, p - 1) && letter(n, p) || p == range.location && n.character(at: NSMaxRange(written) - 1) == 0x5C)
        if !joins, NSMaxRange(range) <= p { return range }
        if !joins, range.location >= NSMaxRange(removed) { return NSRange(location: range.location + delta, length: range.length) }
        let start = min(range.location, p), end = max(NSMaxRange(range), NSMaxRange(removed)) + delta
        return NSRange(location: start, length: max(0, end - start))
    }

    /// What a fix button says for the repair `old` -> `new`: the whole command it touches as it
    /// reads after the repair (\mahcal -> \mathcal only inserts a t), or, when the repair only
    /// deletes, what it deletes (`removes`: shown struck through). Letters deleted from a
    /// command's name rename it (\betta -> \beta), so that label is the new name. Long ones cut.
    public static func fixLabel(from old: String, to new: String) -> (text: String, removes: Bool)? {
        guard old != new else { return nil }
        let o = old as NSString, n = new as NSString
        let written = changedRange(from: old, to: new)
        var (text, range, removes) = (n, wholeCommand(written, in: n), false)
        if written.length == 0 {
            let deleted = changedRange(from: new, to: old)
            let renamed = wholeCommand(NSRange(location: deleted.location, length: 0), in: n)
            let letters = o.substring(with: deleted).unicodeScalars.allSatisfy(CharacterSet.letters.contains)
            if !(letters && renamed.length > 1 && n.character(at: renamed.location) == 0x5C) {
                (text, range, removes) = (o, deleted, true)
            }
        }
        let flat = text.substring(with: range).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        // a long one cut in the middle: both ends say where the fix starts and ends
        return (flat.count > 28 ? flat.prefix(13) + "…" + flat.suffix(14) : flat, removes)
    }

    /// `range` grown into the name it is part of: over the letters before it when it starts with
    /// a letter, after it when it ends with a letter or a backslash (an empty range: both), and
    /// the backslash before them; a range ending on a lone backslash takes the character after
    /// it (a control symbol, `\&`). `\frac{a}{b` + `}` stays `}`, `R` + `\&D` gives `\&`.
    private static func wholeCommand(_ range: NSRange, in text: NSString) -> NSRange {
        func letter(_ i: Int) -> Bool { i >= 0 && i < text.length && CharacterSet.letters.contains(UnicodeScalar(text.character(at: i)) ?? " ") }
        func backslash(_ i: Int) -> Bool { i >= 0 && i < text.length && text.character(at: i) == 0x5C }
        var (start, end) = (range.location, NSMaxRange(range))
        let empty = range.length == 0
        if empty || letter(start) { while letter(start - 1) { start -= 1 } }
        if empty || letter(end - 1) || backslash(end - 1) { while letter(end) { end += 1 } }
        if backslash(start - 1) { start -= 1 }
        if end > start, backslash(end - 1), end < text.length, !letter(end) { end += 1 }
        return NSRange(location: start, length: end - start)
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
        try await compile(eq, options: options).error
    }

    /// `failure`, with the PDF when it compiles.
    private static func compile(_ eq: Equation, options: CompileOptions) async throws -> (pdf: Data?, error: TeXError?) {
        let stop = RenderStop()
        return try await withTaskCancellationHandler {
            try await Task.detached {
                do { return (try render(eq, options: options, stop: stop), nil) }
                catch let cancelled as CancellationError { throw cancelled }
                catch { return (nil, error as? TeXError ?? TeXError(summary: "\(error)", log: "")) }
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
        // once answered with a worked example instead (since removed), which compiled. Nothing
        // invented: answers that compile can still add terms (`inventsNothing`)
        if let answer = answers(from: reply.content).first, case let source = unframed(answer, mode: eq.mode), source != eq.source,
           source.count * 2 >= eq.source.count, inventsNothing(source, from: eq.source) {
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

    /// The commands `answer` adds are paid for by what it removes: commands, and non-ASCII
    /// characters (∈ -> \in). Closing a pair, and \text around a non-ASCII word (x \text{où} y),
    /// are free. On real formulas the model added `\norm{...}` and `^n \subset \mathbb{R}^n`, which
    /// compile (corpus eval, 27 Dec: 11 wrong answers refused, no right one, of 183).
    static func inventsNothing(_ answer: String, from source: String) -> Bool {
        func count<S: Sequence>(_ items: S) -> [String: Int] where S.Element: StringProtocol {
            items.reduce(into: [:]) { $0[String($1), default: 0] += 1 }
        }
        let commands = /\\[A-Za-z]+/
        let had = count(source.matches(of: commands).map(\.output)), has = count(answer.matches(of: commands).map(\.output))
        var free = [#"\left"#, #"\right"#, #"\begin"#, #"\end"#].reduce(into: [String: Int]()) { $0[$1] = .max }
        free[#"\text"#] = answer.matches(of: /\\text\{([^{}]*)\}/).filter { $0.output.1.contains { !$0.isASCII } }.count
        let added = has.reduce(0) { $0 + max(0, $1.value - had[$1.key, default: 0] - free[$1.key, default: 0]) }
        // a command of a package not loaded by default written out (\braket{a}{b}: \langle a \mid
        // b \rangle) pays for three; \to, \cdot, \rm swapped for another pay for one
        let removed = had.reduce(0) { total, c in
            total + (spelledOut.contains(String(c.key.dropFirst())) ? 3 : 1) * max(0, c.value - has[c.key, default: 0])
        }
        let wide = count(source.filter { !$0.isASCII }.map(String.init)), kept = count(answer.filter { !$0.isASCII }.map(String.init))
        return added <= removed + wide.reduce(0) { $0 + max(0, $1.value - kept[$1.key, default: 0]) }
    }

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

    /// The command a misspelt name meant: one edit away (a letter swapped, missing, extra or
    /// wrong) among the loaded packages' names (`Commands`) and the preamble's definitions, the
    /// most used (`Commands.usage`). Nil under 4 letters (\sgn is no typo of \sin, \RR none of
    /// \Re), for a known name plus one or two letters (glued, \betaa: the readings' case), and on
    /// a tie. Names its lists lack still get rewritten (physics's \arccot -> \arccos).
    /// On 18 real typos the model fixed 5, this rule 17 (27 Dec).
    static func nearestCommand(to name: String, preamble: String) -> String? {
        let letters = String(name.dropFirst())
        // a name some package defines is no typo, the package is not loaded: \href is not \ref
        guard letters.count >= 4, !packaged.contains(letters) else { return nil }
        var known = Set(Commands.byPackage["latex"] ?? [])
        // unicode-math's names only say what is no typo (above): as targets they renamed real
        // names of other packages (\Lbrack -> \rbrack) once a math font loads it
        for package in packages(in: preamble) where package != "unicode-math" { known.formUnion(Commands.byPackage[package] ?? []) }
        // the optional brace as its own group after one \s*: two \s* around it re-split every run of blanks
        for m in preamble.matches(of: /\\(?:(?:re|provide)?newcommand\*?|DeclareMathOperator\*?|def)\s*(?:\{\s*)?\\([A-Za-z]+)/) {
            known.insert(String(m.output.1))
        }
        // defined here: TeX named the macro whose body holds the undefined command. A known name
        // after one letter is a name of its own (\napprox, \asin, \diff), not a typo of it, unless
        // that letter is doubled (\ccdot)
        let first = Array(letters.prefix(2))
        if known.contains(letters) || first[0] != first[1] && known.contains(String(letters.dropFirst())) { return nil }
        if known.contains(where: { letters.hasPrefix($0) && (1...2).contains(letters.count - $0.count) }) { return nil }
        // candidates of 4 letters or more (\sign is not \sin), not a case change (\Alpha is not \alpha)
        let close = known.filter { $0.count >= 4 && $0.lowercased() != letters.lowercased() && oneEdit(letters, $0) }.sorted { Commands.usage[$0, default: 0] > Commands.usage[$1, default: 0] }
        guard let best = close.first, close.count == 1 || Commands.usage[best, default: 0] > Commands.usage[close[1], default: 0] else { return nil }
        return "\\" + best
    }

    /// `a` and `b` differ by one edit: a letter wrong, missing, extra, or two neighbours swapped.
    static func oneEdit(_ a: String, _ b: String) -> Bool {
        guard abs(a.count - b.count) <= 1, a != b else { return false }
        let a = Array(a), b = Array(b)
        var i = 0
        while i < min(a.count, b.count), a[i] == b[i] { i += 1 }
        if a.count != b.count {
            let (short, long) = a.count < b.count ? (a, b) : (b, a)
            return short[i...] == long[(i + 1)...]
        }
        return a[(i + 1)...] == b[(i + 1)...]
            || i + 1 < a.count && a[i] == b[i + 1] && a[i + 1] == b[i] && a[(i + 2)...] == b[(i + 2)...]
    }

    /// A misspelt command replaced by the nearest known one (`nearestCommand`), or nil. A guess,
    /// tried after the other rules.
    static func typoFix(_ source: String, error: String, preamble: String) -> String? {
        guard error.contains("Undefined control sequence"), let name = undefinedCommand(in: error),
              let meant = nearestCommand(to: name, preamble: preamble) else { return nil }
        let fixed = source.replacing(try! Regex(NSRegularExpression.escapedPattern(for: name) + "(?![A-Za-z])"), with: meant)
        return fixed != source ? fixed : nil
    }

    /// Every name some package defines (`Commands`).
    static let packaged = Set(Commands.byPackage.values.joined())
    /// The names only packages outside the default preamble define, unicode-math aside: its
    /// table holds amssymb names our amssymb list leaves out (\approxeq), no package calls.
    static let spelledOut = Set(Commands.byPackage.filter { !["latex", "amsmath", "amssymb", "unicode-math"].contains($0.key) }.values.joined())
        .subtracting(["latex", "amsmath", "amssymb"].flatMap { Commands.byPackage[$0] ?? [] })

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
    /// `certainOnly`: not \bra and \ket, whose output next to each other (⟨a||b⟩) is not what
    /// physics meant (⟨a|b⟩), so the model is not handed it as settled.
    static func substitute(_ source: String, error: String, certainOnly: Bool = false) -> String? {
        guard error.contains("Undefined control sequence"), let name = undefinedCommand(in: error),
              !(certainOnly && [#"\bra"#, #"\ket"#].contains(name)),
              let fixed = substituting(name, in: source), fixed != source else { return nil }
        return fixed
    }

    /// A \url argument written so that \texttt prints it: TeX's characters escaped, the escapes
    /// already written (\_, \#) kept, any other backslash and the caret printed as characters.
    static func textEscaped(_ s: ArraySlice<Character>) -> String {
        var out = "", escaped = false
        for (k, c) in zip(s.indices, s) {
            if escaped { out.append(c); escaped = false; continue }
            switch c {
            case "\\":
                if k + 1 < s.endIndex, "_#%&$~^{}".contains(s[k + 1]) { out.append(c); escaped = true }
                else { out += #"\textbackslash{}"# }
            case "~": out += #"\textasciitilde{}"#
            case "^": out += #"\textasciicircum{}"#
            case "_", "#", "%", "&", "$": out += "\\" + String(c)
            default: out.append(c)
            }
        }
        return out
    }

    /// Every `\name` (not a longer command) replaced from `substitutes`; nil when `name` is not
    /// in it. An occurrence of a #1 command without a brace argument is left as written. Linear:
    /// the braces are matched once, not searched from each occurrence.
    static func substituting(_ name: String, in source: String) -> String? {
        guard let template = substitutes[String(name.dropFirst())] else { return nil }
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

    /// The source with & and # escaped wherever TeX reads text (prose in text mode, the argument
    /// of \text and its kin, outside any $...$ inside them), and _ there too when it ends a word
    /// of two letters or more (run_02, max_iter: x_1, a_ij read as math left undelimited). Left
    /// as written: comments, \verb, keys and file names (\ref{sec_intro}), and environments whose
    /// & is TeX's (a tabular, an align* in prose). Nil when there is nothing to escape.
    static func escapingTextSpecials(_ source: String, mode: Mode) -> String? {
        let textCommands: Set<String> = ["text", "textrm", "textit", "textbf", "textsf", "texttt", "textup",
                                         "textnormal", "mbox", "hbox", "emph", "intertext", "shortintertext"]
        // keys and file names: every \ref- and \cite-like command (`referenceNames`), and these
        let keyCommands: Set<String> = ["label", "includegraphics", "input", "include", "href", "url", "hyperref",
                                        "hyperlink", "hypertarget", "color", "textcolor"]
        let referenceCommand = try! Regex(referenceNames)
        let alignmentEnvironments = Set(displayEnvironments.split(separator: "|").map(String.init)).union(["tabular", "tabularx", "array", "math"])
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
                    if command == "verb", j < s.count { // \verb|...|, \verb*|...|: as written
                        if s[j] == "*", j + 1 < s.count { j += 1 }
                        let delimiter = s[j]
                        j += 1
                        while j < s.count, s[j] != delimiter { j += 1 }
                        i = j + 1
                        continue
                    }
                    // TeX skips blanks before the argument: \begin {tabular}
                    var b = j
                    if command == "begin" || command == "end" { while b < s.count, s[b] == " " || s[b] == "\t" || s[b] == "\n" { b += 1 } }
                    if command == "begin" || command == "end", b < s.count, s[b] == "{" {
                        var e = b + 1
                        while e < s.count, s[e].isLetter { e += 1 }
                        let environment = String(s[b + 1..<e])
                        if e < s.count, s[e] == "*" { e += 1 }
                        if e < s.count, s[e] == "}", alignmentEnvironments.contains(environment) {
                            let closer = #"\end{"# + String(s[b + 1..<e]) + "}"
                            if command == "begin" { frames.append((false, closer)) }
                            else if frames.last!.closer == closer { frames.removeLast() }
                            i = e + 1
                            continue
                        }
                    }
                    textArgument = textCommands.contains(command)
                    keyArgument = keyCommands.contains(command) || command.wholeMatch(of: referenceCommand) != nil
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
        if strayRight(error), let pair = pairingStrayRight(source) { return [pair] }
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

    /// A \right with no \left: "Extra \right." at the formula's level; inside a brace group TeX
    /// closes the group there instead ("Missing } inserted"), then `pairingStrayRight` finds it
    /// or not (a brace simply left open).
    static func strayRight(_ error: String) -> Bool {
        error.contains(#"Extra \right."#) || error.contains("Missing } inserted")
    }

    /// For "Extra }": the source without its first } that closes nothing, or nil (a } closing a
    /// group with a \left open: TeX says "forgotten \right", the braces balance, nil).
    /// A guess, after the model's answer: a dropped { gives the same message, and there the
    /// removal changes the formula (x^{2+y} written x^2+y}). On real formulas (28 Dec): right on 21
    /// of 21 extra braces, wrong on 9 of 9 dropped {. Skips comments and escaped braces; not
    /// \verb, whose braces and \bgroup count (text mode only; `{\bfseries \verb|}| a } x } b`).
    static func withoutExtraBrace(_ source: String) -> String? {
        let text = source[...]
        var depth = 0, i = text.startIndex
        while i < text.endIndex {
            switch text[i] {
            case "\\":
                let name = controlSequence(at: i, in: text)
                // \bgroup and \egroup are braces to TeX
                if text[name] == #"\bgroup"# { depth += 1 } else if text[name] == #"\egroup"#, depth > 0 { depth -= 1 }
                i = name.upperBound; continue
            case "%": i = text[i...].firstIndex(where: \.isNewline) ?? text.endIndex; continue
            case "{": depth += 1
            case "}" where depth == 0: return String(text[..<i] + text[text.index(after: i)...])
            case "}": depth -= 1
            default: break
            }
            i = text.index(after: i)
        }
        return nil
    }

    /// For a stray \right (`strayRight`): the first \right with no \left open in its group, paired, then
    /// removed (the model swapped it for \left, or gave the source back). The
    /// pairing puts \left on the nearest opener of the delimiter's kind left open in that group
    /// (in place of a size command: \Big| becomes \left|), else \left and the opener at the
    /// group's start, unless a relation sits before it in the group: then the removal alone.
    /// Nil when no \right is stray or its delimiter has no known opener.
    static func pairingStrayRight(_ source: String) -> [String]? {
        let text = source[...]
        let openerOf: [Substring: Substring] = [")": "(", "]": "[", #"\}"#: #"\{"#, #"\rangle"#: #"\langle"#, "|": "|", #"\|"#: #"\|"#,
                                                #"\rfloor"#: #"\lfloor"#, #"\rceil"#: #"\lceil"#, ".": "."]
        // a delimiter spelt by name is that delimiter (\lvert x \right| pairs with \lvert)
        let alias: [Substring: Substring] = [#"\lvert"#: "|", #"\rvert"#: "|", #"\vert"#: "|", #"\lVert"#: #"\|"#, #"\rVert"#: #"\|"#,
                                             #"\Vert"#: #"\|"#, #"\lbrace"#: #"\{"#, #"\rbrace"#: #"\}"#, #"\lbrack"#: "[", #"\rbrack"#: "]"]
        let plainOpeners = Set(openerOf.values).subtracting(["|", #"\|"#, "."])
        struct Open { let opener: Substring, at: String.Index, size: Range<String.Index>? }
        struct Group { let start: String.Index; var lefts = 0; var open: [Open] = []; var related = false; var bars: [Substring: Int] = [:] }
        var groups = [Group(start: text.startIndex)]
        func token(at i: String.Index) -> Range<String.Index> {
            text[i] == "\\" ? controlSequence(at: i, in: text) : i..<text.index(after: i)
        }
        func kind(_ r: Range<String.Index>) -> Substring { alias[text[r]] ?? text[r] }
        func skipSpaces(_ i: String.Index) -> String.Index { text[i...].firstIndex { $0 != " " } ?? text.endIndex }
        var i = text.startIndex
        while i < text.endIndex {
            switch text[i] {
            case "%": i = text[i...].firstIndex(where: \.isNewline) ?? text.endIndex; continue
            case "{": groups.append(Group(start: text.index(after: i))); i = text.index(after: i); continue
            case "}": if groups.count > 1 { groups.removeLast() }; i = text.index(after: i); continue
            default: break
            }
            var t = token(at: i)
            var size: Range<String.Index>?
            if text[t].wholeMatch(of: /\\[bB]igg?[lmr]?/) != nil, case let d = skipSpaces(t.upperBound), d < text.endIndex,
               case let next = token(at: d), openerOf[kind(next)] != nil || plainOpeners.contains(kind(next)) {
                (size, t) = (t, next) // a sized delimiter: the size command goes with it
            }
            let word = kind(t)
            if word == #"\left"# || word == #"\right"#, case let d = skipSpaces(t.upperBound), d < text.endIndex {
                let delimiter = token(at: d)
                if word == #"\left"# {
                    groups[groups.count - 1].lefts += 1
                } else if groups[groups.count - 1].lefts > 0 {
                    groups[groups.count - 1].lefts -= 1
                } else {
                    guard let opener = openerOf[kind(delimiter)] else { return nil }
                    let group = groups[groups.count - 1]
                    var paired = source
                    // two bars or more before it: which one opens is a guess (|x + |y| \right|)
                    if group.bars[opener, default: 0] > 1 {
                        // the removal alone
                    } else if let o = group.open.last(where: { $0.opener == opener }) {
                        if let size = o.size { paired.replaceSubrange(size, with: #"\left"#) } else { paired.insert(contentsOf: #"\left"#, at: o.at) }
                    } else if !group.related {
                        paired.insert(contentsOf: #"\left"# + opener + " ", at: group.start)
                    }
                    // \right. removed whole: a bare . would print
                    let removed = source.replacingCharacters(in: t.lowerBound..<(opener == "." ? delimiter.upperBound : delimiter.lowerBound), with: "")
                    // after a relation, the group's start is a guess: c^\dagger_n = \frac{1}{2}\left(...
                    // lost its \left, the start went before c^\dagger_n (real formulas: 3 of 3 wrong)
                    return paired == source ? [removed] : [paired, removed]
                }
                i = delimiter.upperBound
                continue
            }
            // in place: a copy of the stack, appended to, would copy it whole at every token
            let top = groups.count - 1
            if Self.relations.contains(word) { groups[top].related = true }
            if word == "|" || word == #"\|"# {
                groups[top].bars[word, default: 0] += 1
                if groups[top].open.last?.opener == word { groups[top].open.removeLast() } else { groups[top].open.append(Open(opener: word, at: t.lowerBound, size: size)) }
            } else if plainOpeners.contains(word) {
                groups[top].open.append(Open(opener: word, at: t.lowerBound, size: size))
            } else if let o = openerOf[word], groups[top].open.last?.opener == o {
                groups[top].open.removeLast()
            }
            i = t.upperBound
        }
        return nil
    }

    /// Relations and row or cell breaks: a \left rarely spans one.
    static let relations: Set<Substring> = ["=", "<", ">", "&", #"\\"#, #"\le"#, #"\leq"#, #"\ge"#, #"\geq"#, #"\ne"#, #"\neq"#,
                                            #"\approx"#, #"\equiv"#, #"\sim"#, #"\simeq"#, #"\propto"#, #"\to"#, #"\implies"#]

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
            if near.hasPrefix("\\begin{preview}") || near.hasPrefix("..."),
               // cut between } and $, the $ is all that is left of the template's end
               let end = near.firstRange(of: "}$") ?? (near.hasPrefix("...$\\displaystyle") ? near.range(of: "...$") : nil) {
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
