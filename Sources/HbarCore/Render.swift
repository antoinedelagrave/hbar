import Foundation

public struct TeXError: Error, CustomStringConvertible {
    /// The log's error line (`! ...`, or `file:line: ...` under -file-line-error) and its
    /// `l.<n>` line; n counts from the top of the wrapped document.
    public let summary: String
    public let log: String
    /// The summary is TeX's own error from its log, so about the source: not a missing engine, a
    /// timeout or a refused option, which no repair of the source can fix.
    public var fromLog = false
    public var description: String { summary }
}

/// Source to a cropped PDF, scaled to `fontSize`, carrying LaTeXiT-compatible metadata.
public func render(_ eq: Equation, options: CompileOptions = CompileOptions(), stop: RenderStop? = nil) throws -> Data {
    try renderReporting(eq, options: options, stop: stop).pdf
}

/// `render`, plus the \ref and \cite keys TeX could not resolve: a single equation has no
/// document to resolve them in, so they compile and print ?? or [?].
public func renderReporting(_ eq: Equation, options: CompileOptions = CompileOptions(), stop: RenderStop? = nil) throws -> (pdf: Data, unresolved: [String]) {
    // every front end and every reopened PDF passes here; inf or nan would reach the MediaBox
    guard Equation.sizes.contains(eq.fontSize) else {
        throw TeXError(summary: "font size \(eq.fontSize) pt is outside \(Int(Equation.sizes.lowerBound))-\(Int(Equation.sizes.upperBound)) pt", log: "")
    }
    if let b = eq.background, ![b.red, b.green, b.blue].allSatisfy((0...1).contains) {
        throw TeXError(summary: "background colour \(b.components) is outside 0-1", log: "")
    }
    let (pdf, log) = try compile(eq.document(fonts: try options.fontPreamble()), options: options, stop: stop)
    let classSize = log.firstMatch(of: /Preview: Fontsize (\d+(?:\.\d+)?)pt/).flatMap { Double($0.1) } ?? 10
    // the preamble can write this line itself (\typeout): 0pt gave a nan MediaBox
    guard Equation.sizes.contains(classSize) else {
        throw TeXError(summary: "unexpected class font size \(classSize) pt in the TeX log", log: log)
    }
    let stamped = try stamp(pdf, scale: eq.fontSize / classSize, tag: LaTeXiT.tag(for: eq), background: eq.background)
    return (stamped, unresolvedReferences(inLog: log))
}

/// Keys in "LaTeX Warning: Reference `key' on page 1 undefined" (and Citation), in order.
/// TeX wraps log lines at 79 characters, anywhere (inside a key, inside "on page"): the
/// newlines are dropped before matching. The key stops at the next opening quote too: the log
/// is the preamble's to write (\typeout), and an unclosed key scanned to the end of the log
/// for every warning (4000 lines: 40 s per render).
func unresolvedReferences(inLog log: String) -> [String] {
    var keys: [String] = []
    for m in log.replacing("\n", with: "").matches(of: /LaTeX Warning: (?:Reference|Citation) [`'‘]([^`'‘’]*)['’]\s+on page/) {
        let key = String(m.1)
        if !key.isEmpty, !keys.contains(key) { keys.append(key) }
    }
    return keys
}

func compile(_ tex: String, options: CompileOptions, stop: RenderStop? = nil) throws -> (Data, String) {
    let arguments = try options.arguments()
    let engine = options.engine.rawValue
    let binary = URL(fileURLWithPath: options.texBin).appendingPathComponent(engine)
    guard FileManager.default.isExecutableFile(atPath: binary.path) else {
        throw TeXError(summary: "\(engine) not found in \(options.texBin) (install MacTeX, or fix the TeX folder in settings)", log: "")
    }
    // not finite (only reachable by calling HbarCore directly): the default, never a NaN deadline
    let timeout = options.timeout.isFinite ? min(max(options.timeout, 1), 120) : CompileOptions().timeout
    guard FileManager.default.isExecutableFile(atPath: sandboxExec) else {
        throw TeXError(summary: "\(sandboxExec) is missing: Hbar does not run TeX unsandboxed", log: "")
    }
    if options.engine == .lualatex { try indexFonts(texBin: options.texBin) }
    if stop?.isStopped == true { throw CancellationError() }

    let fm = FileManager.default
    // real path: the sandbox matches /private/var/..., not the /var/... symlink
    let dir = URL(fileURLWithPath: realPath(fm.temporaryDirectory.path)).appendingPathComponent("hbar-\(UUID().uuidString)")
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    try tex.write(to: dir.appendingPathComponent("eq.tex"), atomically: true, encoding: .utf8)
    let home = realPath(fm.homeDirectoryForCurrentUser.path)
    let p = try runSandboxed(binary, arguments, in: dir, texBin: options.texBin, timeout: timeout, stop: stop)

    let log = (try? Data(contentsOf: dir.appendingPathComponent("eq.log"))).map { String(decoding: $0, as: UTF8.self) } ?? ""
    if p.terminationStatus == 0, let pdf = try? Data(contentsOf: dir.appendingPathComponent("eq.pdf")) {
        return (pdf, log)
    }
    let parsed = p.terminationReason == .uncaughtSignal ? nil : errorSummary(log)
    // SIGXCPU: the kernel's limit, which may be a lower one Hbar inherited
    let signalled = p.terminationStatus == SIGXCPU ? "TeX timed out after \(cpuLimit(timeout)) s of CPU time"
        : "TeX timed out after \(Int(timeout)) s"
    var summary = p.terminationReason == .uncaughtSignal ? signalled
        : parsed ?? "\(engine) failed (exit \(p.terminationStatus))"
    if ([home] + privateRoots).contains(where: { summary.contains($0 + "/") }) {
        summary += "\nThe sandbox keeps TeX out of your files (/Users, /Volumes), except ~/Library/texmf: put shared .sty and .tex files there"
    }
    throw TeXError(summary: summary, log: log, fromLog: parsed != nil)
}

/// Runs a TeX program under the sandbox in `dir`, stopped (SIGTERM) after `timeout` seconds,
/// or at once by `stop` (then throws CancellationError).
private func runSandboxed(_ binary: URL, _ arguments: [String], in dir: URL, texBin: String, timeout: Double,
                          stop: RenderStop? = nil) throws -> Process {
    let p = sandboxedProcess(binary, arguments, in: dir, texBin: texBin, timeout: timeout)
    try p.run()
    let pid = p.processIdentifier
    // Process starts the engine in its own process group: the group takes helpers (mktexpk, xdvipdfmx) with it
    let target = getpgid(pid) == pid ? -pid : pid
    let killer = DispatchWorkItem { kill(target, SIGTERM) }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
    if let stop, !stop.started(target) { kill(target, SIGTERM) } // stopped while it was starting
    p.waitUntilExit()
    killer.cancel()
    if let stop {
        stop.finished()
        if stop.isStopped { throw CancellationError() }
    }
    return p
}

/// The CPU seconds TeX gets: `timeout`, unless Hbar inherited a lower hard limit, which the
/// `ulimit` in sandboxedProcess cannot raise; TeX then keeps the inherited soft limit.
func cpuLimit(_ timeout: Double) -> Int {
    let wanted = Int(timeout.rounded(.up))
    var r = rlimit()
    guard getrlimit(RLIMIT_CPU, &r) == 0, r.rlim_max < rlim_t(wanted) else { return wanted }
    return Int(r.rlim_cur)
}

/// The TeX process, not started: sandboxed, and limited to `timeout` seconds of CPU by the
/// kernel (SIGXCPU, inherited by helpers). That limit lives in TeX itself: the timeout in
/// runSandboxed lives in this process, so a TeX left behind by a quit or a crash mid-render
/// (a looping preamble) ran on at full CPU after Hbar was gone.
func sandboxedProcess(_ binary: URL, _ arguments: [String], in dir: URL, texBin: String, timeout: Double,
                      environment: [String: String] = ProcessInfo.processInfo.environment) -> Process {
    let home = realPath(FileManager.default.homeDirectoryForCurrentUser.path)
    let p = Process()
    // sh sets the limit and execs sandbox-exec (same pid, so still the group leader); the
    // command comes through "$0" "$@", never through the shell's parser. `;`, not `&&`: under a
    // lower inherited hard limit `ulimit` fails, and TeX must still run (under the inherited
    // soft limit, cpuLimit); a lower soft limit alone is raised to the timeout
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    // -no-shell-escape (in arguments()) and the sandbox: reopened equations compile someone else's preamble
    p.arguments = ["-c", "ulimit -t \(Int(timeout.rounded(.up))) 2>/dev/null; exec \"$0\" \"$@\"", sandboxExec,
                   "-p", sandboxProfile,
                   "-D", "HOME=\(home)", "-D", "JOB=\(dir.path)",
                   "-D", "TEXROOT=\(texRoot(binDir: realPath(texBin), denied: [home] + privateRoots + [userTempRoot]))",
                   "-D", "TEXLIVE=\(home)/Library/texlive", "-D", "TEXMF=\(home)/Library/texmf",
                   "-D", "FONTS=\(home)/Library/Fonts",
                   binary.path] + arguments
    p.currentDirectoryURL = dir
    var env = environment
    // an exported bash function named ulimit would replace the builtin and skip the limit;
    // SHELLOPTS and BASHOPTS set shell options at startup (errexit: a failed ulimit ends sh)
    env = env.filter { !$0.key.hasPrefix("BASH_FUNC_") && $0.key != "SHELLOPTS" && $0.key != "BASHOPTS" }
    // apps launched from Finder do not inherit the shell's PATH; engines call kpsewhich, xdvipdfmx
    env["PATH"] = texBin + ":/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
    env["TMPDIR"] = dir.path // helpers such as mktexpk write their temporary files there
    p.environment = env
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    return p
}

/// Stops a render from another thread, for a front end whose input changed meanwhile: `stop()`
/// kills TeX's process group at once (helpers included), or keeps TeX from starting, and the
/// render throws CancellationError. Without it a stale render ran to its end, TeX up to the
/// timeout, one more per pause in typing. One stop per render: it remembers one TeX process.
public final class RenderStop: @unchecked Sendable {
    private let lock = NSLock()
    /// kill(2)'s target while TeX runs: minus the group's id, or the pid.
    private var target: pid_t?
    private var stopped = false

    public init() {}

    public func stop() {
        lock.withLock {
            stopped = true
            if let target { kill(target, SIGTERM) }
        }
    }

    var isStopped: Bool { lock.withLock { stopped } }

    /// TeX is running (for tests: stop it mid-render, not before it starts).
    var isRunning: Bool { lock.withLock { target != nil } }

    /// TeX is running as `target`; false when stop() came first, so the caller kills it.
    func started(_ target: pid_t) -> Bool {
        lock.withLock {
            self.target = target
            return !stopped
        }
    }

    /// TeX has exited: its id may be reused, never signal it again.
    func finished() { lock.withLock { target = nil } }
}

/// lualatex's font index (luaotfload) is built on its first font lookup by name: 14 s with
/// luaotfload-tool, 35 s inside lualatex on a fresh TeX Live here. A render's timeout killed
/// it before it was saved, so every later render timed out too. So it is updated once per
/// process before the first lualatex render, with its own limit (later updates only look for
/// new fonts, ~1 s). Parallel renders wait on the lock; the outcome is kept, a failure included.
public func indexFonts(texBin: String) throws {
    try fontIndex.ensure(texBin)
}

private final class FontIndex: @unchecked Sendable {
    private let lock = NSLock()
    private var outcomes: [String: TeXError?] = [:]

    func ensure(_ texBin: String) throws {
        lock.lock()
        defer { lock.unlock() }
        if let known = outcomes[texBin] {
            if let error = known { throw error }
            return
        }
        let error = update(texBin)
        outcomes[texBin] = error
        if let error { throw error }
    }

    private func update(_ texBin: String) -> TeXError? {
        let tool = URL(fileURLWithPath: texBin).appendingPathComponent("luaotfload-tool")
        // without the tool lualatex builds the index itself, as before
        guard FileManager.default.isExecutableFile(atPath: tool.path) else { return nil }
        let fm = FileManager.default
        let dir = URL(fileURLWithPath: realPath(fm.temporaryDirectory.path)).appendingPathComponent("hbar-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: dir) }
            let p = try runSandboxed(tool, ["--update"], in: dir, texBin: texBin, timeout: 120)
            if p.terminationStatus == 0 { return nil }
            let what = p.terminationReason != .uncaughtSignal ? "failed (exit \(p.terminationStatus))"
                : p.terminationStatus == SIGXCPU ? "timed out after \(cpuLimit(120)) s of CPU time" : "timed out after 120 s"
            return TeXError(summary: "lualatex's font index (luaotfload-tool --update) \(what)", log: "")
        } catch {
            return TeXError(summary: "lualatex's font index (luaotfload-tool --update): \(error)", log: "")
        }
    }
}

private let fontIndex = FontIndex()

private let sandboxExec = "/usr/bin/sandbox-exec"

/// Where people's files live, besides the home folder (other users, /Users/Shared, external drives).
private let privateRoots = ["/Users", "/Volumes"]

/// Per-user temporary and cache folders of every app (Hbar's dragged equation.pdf too); the job
/// folder inside is allowed again by a later rule.
private let userTempRoot = "/private/var/folders"

/// TeX can read any file you can and hide it in the PDF (`\openin`, Lua `io.open`), with or
/// without shell escape, and an equation reopened from someone's PDF compiles their preamble.
/// So: no network; under the home folder, `privateRoots` and `userTempRoot`, read only fonts
/// and TeX's own trees; write only in the job folder and TeX's user cache (luaotfload,
/// mktexpk). Later rules win.
// Mac TeX Live defaults for TEXMFHOME and TEXMFVAR; read them with kpsewhich if someone moves them
private let sandboxProfile = """
    (version 1)
    (allow default)
    (deny network*)
    (deny file-read-data (subpath (param "HOME")) \((privateRoots + [userTempRoot]).map { "(subpath \"\($0)\")" }.joined(separator: " ")))
    (deny file-write*)
    (allow file-read-data (subpath (param "TEXROOT")) (subpath (param "TEXMF")) (subpath (param "FONTS")))
    (allow file-read-data file-write* (subpath (param "JOB")) (subpath (param "TEXLIVE")))
    (allow file-write* (literal "/dev/null") (literal "/dev/dtracehelper"))
    """

private func realPath(_ path: String) -> String {
    guard let p = realpath(path, nil) else { return path }
    defer { free(p) }
    return String(cString: p)
}

/// What the sandbox lets TeX read, for an install under a denied folder: the TeX Live root
/// for <root>/bin/<arch>, else the binaries' folder alone; never a denied folder or above.
func texRoot(binDir: String, denied: [String]) -> String {
    let bin = URL(fileURLWithPath: binDir)
    let root = bin.deletingLastPathComponent().deletingLastPathComponent().path
    let slash = { (p: String) in p.hasSuffix("/") ? p : p + "/" }
    let reopensDenied = { (p: String) in denied.contains { slash($0).hasPrefix(slash(p)) } }
    let candidates = bin.deletingLastPathComponent().lastPathComponent == "bin" ? [root, binDir] : [binDir]
    return candidates.first { !reopensDenied($0) } ?? "/var/empty"
}

func errorSummary(_ log: String) -> String? {
    let lines = log.components(separatedBy: "\n")
    // "! message", or "file:line: message" under -file-line-error
    guard let i = lines.firstIndex(where: { $0.hasPrefix("!") || $0.firstMatch(of: /^[^\s:]+:\d+:\s/) != nil })
    else { return nil }
    // \PackageError and \ClassError put the reason on "(name)  ..." continuation lines
    let reason = lines[(i + 1)...].prefix { $0.hasPrefix("(") }.map { $0.replacing(/^\([^)]*\)\s*/, with: "") }
    let message = ([lines[i]] + reason).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
    return ([message] + lines[i...].filter { $0.hasPrefix("l.") }.prefix(1)).joined(separator: "\n")
}

/// Scales the page and adds the metadata tag by appending an incremental update to TeX's
/// PDF. Not by redrawing through Quartz: Quartz re-embeds every font and corrupts some Type 1
/// fonts (Libertinus). The tag is invisible (3 Tr) Courier text at scale 1e-6
/// in the page's own content, where LaTeXiT's reader looks (a Tj scan, LatexitEquation.m).
/// A `background` fills the page before TeX's content, as LaTeXiT's export draws it
/// (LaTeXProcessor.m:2202).
/// Needs object streams off (Equation.document, CompileOptions.arguments): page, resources and
/// trailer in plain text.
// hyperref link rectangles (/Annots) are not scaled; map their /Rect if links ever matter
func stamp(_ pdf: Data, scale: Double, tag: String, background: RGB? = nil) throws -> Data {
    func fail(_ why: String) -> TeXError { TeXError(summary: "unexpected PDF from TeX: \(why)", log: "") }
    // Latin-1 maps each byte to one character, so binary font streams survive the round trip
    guard let text = String(data: pdf, encoding: .isoLatin1) else { throw fail("unreadable") }
    func object(_ n: String) -> String? {
        (try? Regex("(?:^|\\s)\(n) 0 obj([\\s\\S]*?)endobj"))
            .flatMap { text.firstMatch(of: $0) }.flatMap { $0.output[1].substring.map(String.init) }
    }

    // the page: the only dict with /Type /Page (not /Pages). \b: from inside a run of digits
    // (a preamble's \pdfobj), each start searched the rest of the run (64K digits: 35 s)
    guard let typeRange = text.firstRange(of: /\/Type\s*\/Page(?!s)/),
          let header = text[..<typeRange.lowerBound].matches(of: /\b(\d+) 0 obj/).last,
          let pageNum = Int(header.output.1), // a preamble's \pdfobj can fake a page with any number
          let pageEnd = text[typeRange.upperBound...].firstRange(of: "endobj")
    else { throw fail("no page") }
    var page = String(text[header.range.upperBound..<pageEnd.lowerBound])

    // TeX's trailer is the file's last "trailer"; a preamble's \pdfobj can write the word earlier
    guard let last = text.range(of: "trailer", options: .backwards),
          let trailer = text[last.lowerBound...].prefixMatch(of: /trailer\s*<<([\s\S]*?)>>\s*startxref\s*(\d+)/)
    else {
        throw fail("compressed xref (object streams on?)")
    }
    guard let size = trailer.output.1.firstMatch(of: /\/Size\s+(\d+)/).flatMap({ Int($0.output.1) }) else {
        throw fail("no /Size")
    }
    let (pre, post, font, resources) = (size, size + 1, size + 2, size + 3)

    guard let resRef = page.firstMatch(of: /\/Resources\s+(\d+) 0 R/),
          var res = object(String(resRef.output.1))?.trimmingCharacters(in: .whitespacesAndNewlines)
    else { throw fail("no indirect /Resources") }
    // an indirect /Font dict would get a second /Font key, and readers keep only one of them
    if res.firstMatch(of: /\/Font\s+\d+\s+\d+\s+R/) != nil { throw fail("indirect /Font") }
    if let f = res.firstRange(of: /\/Font\s*<</) {
        res.insert(contentsOf: " /LXTag \(font) 0 R ", at: f.upperBound)
    } else if res.hasPrefix("<<") {
        res.insert(contentsOf: " /Font << /LXTag \(font) 0 R >> ", at: res.index(res.startIndex, offsetBy: 2))
    } else { throw fail("odd /Resources") }

    // xdvipdfmx puts the MediaBox on the parent /Pages node (inherited); copy it onto the page,
    // where a page's own box wins, so the scaling below has one box to rewrite. The array
    // classes exclude `[` too: the page dict is the preamble's to fill (\pdfpageattr), and each
    // unclosed `[` scanned to the end (16K of them: 63 s)
    if page.firstMatch(of: /\/MediaBox/) == nil {
        guard let parent = page.firstMatch(of: /\/Parent\s+(\d+) 0 R/),
              let box = object(String(parent.output.1))?.firstMatch(of: /\/MediaBox\s*\[[^\[\]]*\]/),
              let open = page.firstRange(of: "<<")
        else { throw fail("no /MediaBox") }
        page.insert(contentsOf: String(box.output) + " ", at: open.upperBound)
    }
    let numbers = { (s: Substring) in s.split(whereSeparator: \.isWhitespace).compactMap { Double($0) } }
    guard let media = page.firstMatch(of: /\/MediaBox\s*\[([^\[\]]*)\]/).map({ numbers($0.output.1) }),
          media.count == 4 else { throw fail("no /MediaBox") }
    let (x0, y0) = (media[0], media[1])
    let f6 = { (v: Double) in String(format: "%.6f", v) }
    page.replace(/\/(MediaBox|CropBox|BleedBox|TrimBox|ArtBox)\s*\[([^\[\]]*)\]/) { m in
        let v = numbers(m.output.2)
        guard v.count == 4 else { return String(m.output.0) }
        return "/\(m.output.1) [\(f6((v[0] - x0) * scale)) \(f6((v[1] - y0) * scale)) \(f6((v[2] - x0) * scale)) \(f6((v[3] - y0) * scale))]"
    }
    page.replace(/\/Contents\s*(\[([^\[\]]*)\]|\d+ 0 R)/) { m in
        "/Contents [\(pre) 0 R \(m.output.2.map(String.init) ?? String(m.output.1)) \(post) 0 R]"
    }
    page.replace(resRef.output.0, with: "/Resources \(resources) 0 R")

    let height = (media[3] - y0) * scale
    // own q/Q: TeX's content starts from the default state, black fill included
    let fill = background.map { "q \($0.components) rg 0 0 \(f6((media[2] - x0) * scale)) \(f6(height)) re f Q\n" } ?? ""
    let objects: [(Int, String)] = [
        (pre, stream(fill + "q \(f6(scale)) 0 0 \(f6(scale)) \(f6(-x0 * scale)) \(f6(-y0 * scale)) cm\n")),
        (post, stream("Q\nBT 3 Tr /LXTag 1 Tf 0.000001 0 0 0.000001 0 \(f6(height)) Tm (\(tag)) Tj ET\n")),
        (font, "<< /Type /Font /Subtype /Type1 /BaseFont /Courier >>"),
        (resources, res),
        (pageNum, page.trimmingCharacters(in: .whitespacesAndNewlines)),
    ]
    var out = pdf
    out.append(Data("\n".utf8))
    var xref = "xref\n"
    for (n, body) in objects {
        xref += "\(n) 1\n" + String(format: "%010d 00000 n \n", out.count)
        out.append("\(n) 0 obj\n\(body)\nendobj\n".data(using: .isoLatin1)!)
    }
    var dict = String(trailer.output.1)
    dict.replace(/\/(Size|Prev)\s+\d+/, with: "")
    let xrefAt = out.count
    out.append(Data("\(xref)trailer\n<< \(dict) /Size \(size + 4) /Prev \(trailer.output.2) >>\nstartxref\n\(xrefAt)\n%%EOF\n".utf8))
    return out
}

private func stream(_ content: String) -> String {
    "<< /Length \(content.utf8.count) >>\nstream\n\(content)\nendstream"
}
