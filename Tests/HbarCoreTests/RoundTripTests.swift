import CoreGraphics
import Foundation
@testable import HbarCore
import ImageIO
import Testing
import zlib

let fixture = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("experiments/fixtures/latexit-2.16.6.pdf")

@Test func readsLaTeXiTExport() throws {
    let eq = try #require(LaTeXiT.equation(inPDF: Data(contentsOf: fixture)))
    #expect(eq.source == "\\mathcal{P} = \\tau_x\\mathcal{K}")
    #expect(eq.mode == .align)
    #expect(eq.fontSize == 36)
    #expect(eq.preamble.contains("\\usepackage{libertinus}"))
}

/// The value proposition: what we render, we (and LaTeXiT) can reopen. Needs pdflatex.
@Test func renderRoundTrips() throws {
    let eq = Equation(source: "G(\\omega) = \\frac{1}{\\omega - H_0 - \\Sigma(\\omega)} % comment", mode: .inline, fontSize: 24)
    #expect(LaTeXiT.equation(inPDF: try render(eq)) == eq)
}

/// Same round trip under every engine, the OpenType ones with fontspec: each must give
/// `stamp` an uncompressed PDF. Needs a full TeX Live.
@Test(arguments: Engine.allCases) func roundTripsUnderEveryEngine(engine: Engine) throws {
    var options = CompileOptions()
    options.engine = engine
    let preamble = engine == .pdflatex ? Equation.defaultPreamble
        : "\\documentclass[10pt]{article}\n\\usepackage{amsmath}\n\\usepackage{fontspec}\n\\setmainfont{Libertinus Serif}\n"
    let eq = Equation(source: "Energy $E = mc^2$", preamble: preamble, mode: .text)
    #expect(LaTeXiT.equation(inPDF: try render(eq, options: options)) == eq)
}

/// Chosen fonts really land in the PDF under both fontspec engines, a TeX Live math font by
/// file name; pdflatex and TeX specials are refused. Needs a full TeX Live.
@Test(arguments: [Engine.lualatex, .xelatex]) func chosenFontsAreUsed(engine: Engine) throws {
    var options = CompileOptions()
    options.engine = engine
    options.textFont = "Libertinus Serif"
    options.mathFont = "latinmodern-math.otf"
    let pdf = try render(Equation(source: "Energy $E = mc^2$", mode: .text), options: options)
    let text = String(decoding: pdf, as: Unicode.ASCII.self)
    #expect(text.contains("LibertinusSerif-Regular"))
    #expect(text.contains("LatinModernMath-Regular"))
}

@Test func fontOptionsAreChecked() throws {
    var options = CompileOptions()
    #expect(try options.fontPreamble() == "")
    options.textFont = "Libertinus Serif"
    #expect(throws: TeXError.self) { try options.fontPreamble() } // pdflatex
    options.engine = .lualatex
    #expect(try options.fontPreamble() == "\\usepackage{fontspec}\n\\setmainfont{Libertinus Serif}\n")
    options.textFont = "Evil}\\input{/etc/passwd"
    #expect(throws: TeXError.self) { try options.fontPreamble() }
    let math = ["Libertinus Math", "STIX Math", "STIX Two Math", "Fira Math", "Garamond-Math", "KpMath"]
    #expect(CompileOptions.mathPartner(of: "Libertinus Serif", among: math) == "Libertinus Math")
    #expect(CompileOptions.mathPartner(of: "STIX Two Text", among: math) == "STIX Two Math")
    #expect(CompileOptions.mathPartner(of: "Fira Sans", among: math) == "Fira Math")
    #expect(CompileOptions.mathPartner(of: "Firanova", among: math) == nil)
    #expect(CompileOptions.mathPartner(of: "Avenir Next", among: math) == nil)
}

/// Extra arguments cannot turn shell escape back on or move the output; ours come last.
@Test func extraArgumentsAreChecked() throws {
    var options = CompileOptions()
    // TeX accepts any unambiguous prefix of an option name, so prefixes are refused too
    for bad in ["-shell-escape", "--shell-escape", "-enable-write18", "-output-directory=/tmp", "-jobname x",
                "-shell-esc", "-output-dir=/tmp", "--job=x", "-",
                "-cnf-line max_print_line=200", "eq.tex", "'-a",
                // openout_any=a: a reopened preamble could write where every later TeX run looks
                "-cnf-line=openout_any=a", "--cnf-line=openout_any.pdflatex=a", "'-cnf-line=openout_any a'",
                "-cnf=openout_any=a", "'-cnf-line=  openout_any = a'"] {
        options.extraArguments = bad
        #expect(throws: TeXError.self, "\(bad)") { try options.arguments() }
    }
    // and the allowed ones really work: TeX takes -option=value and runs
    options.extraArguments = #"-file-line-error "-cnf-line=max_print_line=200""#
    let args = try options.arguments()
    #expect(args.prefix(2) == ["-file-line-error", "-cnf-line=max_print_line=200"])
    #expect(args.suffix(2) == ["-no-shell-escape", "eq.tex"])
    _ = try render(Equation(source: "x"), options: options)
}

/// stamp appends to TeX's PDF and never rewrites it: redrawing through Quartz re-embedded the
/// fonts and broke Libertinus. Needs pdflatex.
@Test func stampKeepsTeXBytes() throws {
    let (tex, _) = try compile(Equation(source: "x").document, options: CompileOptions())
    #expect(try stamp(tex, scale: 3.6, tag: "t").prefix(tex.count) == tex)
}

/// ⌘/ round-trips, leaves blank lines alone, and a commented preamble line really is dropped
/// by TeX (an unknown package would fail the render). Needs pdflatex.
@Test func commentToggle() throws {
    let pre = "\\documentclass{article}\n\n  \\usepackage{nonexistentpkg}"
    let toggled = LaTeXSyntax.toggleComment(pre)
    #expect(toggled == "% \\documentclass{article}\n\n%   \\usepackage{nonexistentpkg}")
    #expect(LaTeXSyntax.toggleComment(toggled) == pre)
    let line = LaTeXSyntax.toggleComment("  \\usepackage{nonexistentpkg}")
    #expect(throws: (any Error).self) { try render(Equation(source: "x", preamble: "\\documentclass{article}\n" + "  \\usepackage{nonexistentpkg}")) }
    _ = try render(Equation(source: "x", preamble: "\\documentclass{article}\n" + line))
}

/// \% is a percent sign, not a comment; \\% is a line break then a comment.
@Test func commentHighlighting() {
    let comments = { (s: String) in
        LaTeXSyntax.tokens(in: s).filter { $0.kind == .comment }.map { (s as NSString).substring(with: $0.range) }
    }
    #expect(comments("50\\% off % note") == ["% note"])
    #expect(comments("a \\\\% b") == ["% b"])
    #expect(comments("% whole line\nx") == ["% whole line"])
}

/// The editors restyle the whole text on every keystroke, on the main thread, and a reopened
/// source is untrusted: 112 KB of unclosed \begin{ took ~8 s per keystroke (each searched to
/// the end for its closing brace). Environment names are still found.
@Test func highlightingIsLinear() {
    let start = ContinuousClock.now
    _ = LaTeXSyntax.tokens(in: String(repeating: "\\begin{", count: 16000))
    #expect(ContinuousClock.now - start < .seconds(2))
    let s = "\\begin{aligned} x \\end{aligned}"
    let names = LaTeXSyntax.tokens(in: s).filter { $0.kind == .environment }.map { (s as NSString).substring(with: $0.range) }
    #expect(names == ["aligned", "aligned"])
}

/// A reopened equation compiles someone else's preamble: TeX must not read the user's files,
/// through TeX (\openin) or Lua (io.open), while files outside /Users stay readable (the
/// control: the same preamble on /etc/hosts renders). Needs pdflatex and lualatex.
@Test func sandboxKeepsTeXOutOfUserFiles() throws {
    let mine = #filePath // under /Users
    let tex = { (path: String) in
        "\\documentclass{article}\n\\newread\\r \\openin\\r=\(path) \\ifeof\\r \\errmessage{unreadable}\\fi\n"
    }
    _ = try render(Equation(source: "x", preamble: tex("/etc/hosts")))
    #expect(throws: TeXError.self) { try render(Equation(source: "x", preamble: tex(mine))) }

    var lua = CompileOptions()
    lua.engine = .lualatex
    let viaLua = { (path: String) in
        "\\documentclass{article}\n\\directlua{if not io.open(\"\(path)\") then error(\"unreadable\") end}\n"
    }
    _ = try render(Equation(source: "x", preamble: viaLua("/etc/hosts")), options: lua)
    #expect(throws: TeXError.self) { try render(Equation(source: "x", preamble: viaLua(mine)), options: lua) }
}

/// Nor the per-user temporary and cache folders under /private/var/folders (other apps' files,
/// the dragged equation.pdf), though the job folder may sit inside them. Needs pdflatex.
@Test func sandboxKeepsTeXOutOfTemporaryFiles() throws {
    var buffer = [UInt8](repeating: 0, count: Int(PATH_MAX))
    let length = buffer.withUnsafeMutableBufferPointer { b in
        b.withMemoryRebound(to: CChar.self) { confstr(_CS_DARWIN_USER_CACHE_DIR, $0.baseAddress, $0.count) }
    }
    try #require(length > 0)
    let file = URL(fileURLWithPath: String(decoding: buffer.prefix(length - 1), as: UTF8.self)).appendingPathComponent("hbar-test-\(UUID().uuidString).txt")
    try "secret\n".write(to: file, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: file) }
    let pre = "\\documentclass{article}\n\\newread\\r \\openin\\r=\(file.path) \\ifeof\\r \\errmessage{unreadable}\\fi\n"
    #expect(throws: TeXError.self) { try render(Equation(source: "x", preamble: pre)) }
}

/// The sandbox's TeX exception never re-opens home, /Users or /Volumes as a whole.
@Test func texRootStaysNarrow() {
    let denied = ["/Users/a", "/Users", "/Volumes"]
    #expect(texRoot(binDir: "/usr/local/texlive/2026/bin/universal-darwin", denied: denied) == "/usr/local/texlive/2026")
    #expect(texRoot(binDir: "/Users/a/texlive/2026/bin/arm", denied: denied) == "/Users/a/texlive/2026")
    #expect(texRoot(binDir: "/Users/a/bin/arm", denied: denied) == "/Users/a/bin/arm")
    #expect(texRoot(binDir: "/Volumes/bin/arm", denied: denied) == "/Volumes/bin/arm")
    #expect(texRoot(binDir: "/Users/a", denied: denied) == "/var/empty")
    #expect(texRoot(binDir: "/", denied: denied) == "/var/empty")
}

/// Pasted and dropped PDFs are untrusted: a 1.2 MB file of streams that inflate to 60 MB each
/// took 40 s and 1.3 GB before the limits. Each stream now stops at 16 MB and the scan at
/// 128 MB: a real tag behind three such streams is found, and missed once the total is spent.
@Test func hostilePDFIsBounded() throws {
    let bomb = LaTeXiT.deflate(Data(count: 60 << 20))
    let stream = { (body: Data) in Data("<< /Filter /FlateDecode >>\nstream\n".utf8) + body + Data("\nendstream\n".utf8) }
    let tag = stream(LaTeXiT.deflate(Data(try LaTeXiT.tag(for: Equation(source: "x")).utf8)))
    let pdf = Data("%PDF-1.4\n".utf8) + stream(bomb) + stream(bomb) + stream(bomb) + tag
    #expect(LaTeXiT.equation(inPDF: pdf)?.source == "x")
    #expect(LaTeXiT.equation(inPDF: pdf, totalLimit: 32 << 20) == nil)

    let start = ContinuousClock.now
    #expect(LaTeXiT.equation(inPDF: Data("%PDF-1.4\n".utf8) + (1...20).map { _ in stream(bomb) }.reduce(Data(), +)) == nil)
    #expect(ContinuousClock.now - start < .seconds(5))
}

/// Sizes are checked where every front end and reopened PDF meets: render. A reopened size
/// that is not a number falls back to 36, an infinite one is clamped.
@Test func sizesAreChecked() throws {
    for size in [Double.infinity, .nan, 0, -5, 5000] {
        #expect(throws: TeXError.self, "\(size)") { try render(Equation(source: "x", fontSize: size)) }
    }
    let reopened = { (size: Double) in
        LaTeXiT.equation(inPDF: Data(try LaTeXiT.tag(for: Equation(source: "x", fontSize: size)).utf8))?.fontSize
    }
    #expect(try reopened(.nan) == 36)
    #expect(try reopened(.infinity) == Equation.sizes.upperBound)
}

/// The error line reaches the user with or without -file-line-error, which drops the "!".
@Test func errorsAreSummarised() throws {
    for extra in ["", "-file-line-error"] {
        var options = CompileOptions()
        options.extraArguments = extra
        let error = #expect(throws: TeXError.self, "\(extra)") { try render(Equation(source: "\\foo"), options: options) }
        #expect(error?.summary.contains("Undefined control sequence") == true, "\(extra)")
        #expect(error?.summary.contains("\nl.") == true, "\(extra)")
    }
}

/// A source TeX rejects, and the part of it the error points at (nil: nowhere in the source).
struct ErrorSpot: Sendable, CustomTestStringConvertible {
    var mode = Mode.display, engine = Engine.pdflatex, extra = "", preamble = Equation.defaultPreamble
    let source: String, spot: String?
    /// The spot's last occurrence is meant, not its first.
    var last = false
    var testDescription: String { "[\(mode), \(engine)\(extra.isEmpty ? "" : " " + extra)] \(source.prefix(40))" }
}

let longText = "\\text{" + String(repeating: "é", count: 48) + "} + \\betaa + c"
let twice = String(repeating: "a", count: 60) + " + \\betaa"
let errorSpots: [ErrorSpot] = [
    ErrorSpot(source: #"a + \betaa + c"#, spot: #"\betaa"#),
    ErrorSpot(extra: "-file-line-error", source: #"a + \betaa + c"#, spot: #"\betaa"#),
    ErrorSpot(mode: .inline, source: "a\n+ \\betaa\n+ c", spot: #"\betaa"#),
    ErrorSpot(mode: .align, source: "a &= \\alpah \\\\\nb &= c", spot: #"\alpah"#),
    ErrorSpot(mode: .text, source: "see $x^2^3$ here", spot: "^", last: true),
    ErrorSpot(source: "a\t+ \\betaa", spot: #"\betaa"#),
    // TeX cuts a long line on the left; pdfTeX by bytes, through an é
    ErrorSpot(source: longText, spot: #"\betaa"#),
    ErrorSpot(engine: .lualatex, source: longText, spot: #"\betaa"#),
    // the cut line's tail fits twice: what follows the stop decides
    ErrorSpot(source: "\\iffalse " + twice + " + y\\fi " + twice + " + z", spot: #"\betaa"#, last: true),
    // a delimiter is read with its \right
    ErrorSpot(source: #"a + \right)"#, spot: #"\right)"#),
    ErrorSpot(preamble: Equation.defaultPreamble + "\\undefinedcommand\n", source: "x", spot: nil),
    // an unclosed group: TeX notices at the end, the opener is what to close
    ErrorSpot(source: #"\left( a + b"#, spot: #"\left("#),
    ErrorSpot(source: #"{a + b"#, spot: "{"),
    ErrorSpot(source: #"\sqrt{x + \left[ y \right. + z"#, spot: "{"),
    ErrorSpot(source: #"\left( {a} + \left[ b \right] + c"#, spot: #"\left("#),
    ErrorSpot(source: #"\left\langle a, b"#, spot: #"\left\langle"#),
    ErrorSpot(source: #"\{ a + {b"#, spot: "{", last: true),
    ErrorSpot(source: #"{a + \}"#, spot: "{"),
    ErrorSpot(source: #"{a + {b"#, spot: "{", last: true),
    ErrorSpot(source: "{a % }\n+ b", spot: "{"),
    // TeX names no line of the source: "File ended while scanning use of \frac"
    ErrorSpot(source: #"\frac{1}{2"#, spot: "{", last: true),
    ErrorSpot(mode: .text, source: "\\textbf{a\n\nb", spot: "{"),
    // the group TeX stopped in, not one opened after the stop
    ErrorSpot(mode: .align, source: "a &= {b \\\\\nc &= {d", spot: "{"),
    // a \right with no \left closes the brace group it is in ("Missing } inserted"): it is the mistake
    ErrorSpot(source: #"\frac{a}{b \right] c}"#, spot: #"\right]"#),
    ErrorSpot(source: #"\sqrt{x \right) + y} + z"#, spot: #"\right)"#),
    // an undefined command in a macro argument: TeX stops after the whole argument
    ErrorSpot(source: #"\frac{\alpah}{a + b + c}"#, spot: #"\alpah"#),
    ErrorSpot(source: #"\hat{\alpah} + \alpah"#, spot: #"\alpah"#),
    ErrorSpot(mode: .text, source: #"\textbf{if \foo then}"#, spot: #"\foo"#),
    // the undefined command is in the body of a macro of the preamble: the macro is marked
    ErrorSpot(preamble: Equation.defaultPreamble + "\\newcommand{\\sgn}{\\operatornme{sgn}}\n", source: #"a + \sgn(x)"#, spot: #"\sgn"#),
    ErrorSpot(preamble: Equation.defaultPreamble + "\\newcommand{\\sgn}{\\operatornme{sgn}}\n", source: "a % \\operatornme\n + \\sgn(x)", spot: #"\sgn"#),
]

/// The error points at the part of the source TeX stopped at, in every mode, through TeX's
/// cut context lines; never into the preamble or the template.
@Test(arguments: errorSpots) func errorsPointIntoTheSource(_ e: ErrorSpot) throws {
    var options = CompileOptions()
    options.engine = e.engine
    options.extraArguments = e.extra
    let error = #expect(throws: TeXError.self) {
        try render(Equation(source: e.source, preamble: e.preamble, mode: e.mode), options: options)
    }
    let range = error?.sourceRange.flatMap { Range($0, in: e.source) }
    let want = e.spot.flatMap { e.source.range(of: $0, options: e.last ? .backwards : []) }
    #expect(range == want, "\(range.map { String(e.source[$0]) } ?? "nil") at \(range.map { e.source.distance(from: e.source.startIndex, to: $0.lowerBound) } ?? -1); \(error?.summary ?? "")")
}

/// A package error's reason sits on its "(package)" continuation lines, not on the "!" line;
/// without them the message read "! Package fontspec Error:" and nothing else.
@Test func packageErrorsKeepTheirReason() throws {
    var options = CompileOptions()
    options.engine = .xelatex
    options.textFont = "No Such Font"
    let error = #expect(throws: TeXError.self) { try render(Equation(source: "x"), options: options) }
    #expect(error?.summary.contains("\"No Such Font\" cannot be found") == true, "\(error?.summary ?? "")")
}

/// A render that never ends is stopped, not waited for.
@Test func timeoutStopsTeX() throws {
    var options = CompileOptions()
    options.timeout = 1
    let error = #expect(throws: TeXError.self) { try render(Equation(source: "\\loop\\iftrue\\repeat"), options: options) }
    #expect(error?.summary.contains("timed out") == true)
}

/// A timeout that is not a number (only HbarCore's callers can pass one) renders with the
/// default: Int(nan) trapped.
@Test func nonFiniteTimeoutRenders() throws {
    var options = CompileOptions()
    options.timeout = .nan
    _ = try render(Equation(source: "x"), options: options)
}

/// An edit makes the running render pointless: stop() kills TeX at once (here a loop that only
/// the 30 s timeout would end), and a render stopped before it starts never runs TeX.
/// Render and wait both stay off Swift's cooperative pool, which parallel tests fill with blocking
/// renders: a starved await resumed only after TeX's 30 s timeout, so it never saw TeX running.
@Test func stoppedRenderEndsAtOnce() throws {
    let options = { var o = CompileOptions(); o.timeout = 30; return o }()
    let stop = RenderStop()
    let outcome = Outcome()
    let start = ContinuousClock.now
    Thread.detachNewThread {
        do { _ = try render(Equation(source: "\\loop\\iftrue\\repeat"), options: options, stop: stop) } catch { outcome.error = error }
        outcome.done.signal()
    }
    // TeX started: a stop before that would prove nothing about the kill
    while !stop.isRunning, ContinuousClock.now - start < .seconds(10) { Thread.sleep(forTimeInterval: 0.02) }
    try #require(stop.isRunning)
    Thread.sleep(forTimeInterval: 0.3)
    let stopped = ContinuousClock.now
    stop.stop()
    try #require(outcome.done.wait(timeout: .now() + 10) == .success)
    #expect(ContinuousClock.now - stopped < .seconds(3))
    #expect(outcome.error is CancellationError)
    #expect(throws: CancellationError.self) { try render(Equation(source: "x"), stop: stop) }
}

/// The render thread's result: `error` is written before `done` is signalled and read after it.
private final class Outcome: @unchecked Sendable {
    let done = DispatchSemaphore(value: 0)
    var error: (any Error)?
}

/// A job folder holding `eq.tex` for `source`, under the real temporary path (the sandbox
/// matches /private/var/..., not /var/...), and a pdflatex process for it as a render starts it.
private func texJob(_ source: String, timeout: Double,
                    environment: [String: String] = ProcessInfo.processInfo.environment) throws -> (dir: URL, process: Process) {
    let tmp = try #require(realpath(FileManager.default.temporaryDirectory.path, nil))
    defer { free(tmp) }
    let dir = URL(fileURLWithPath: String(cString: tmp)).appendingPathComponent("hbar-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Equation(source: source).document.write(to: dir.appendingPathComponent("eq.tex"), atomically: true, encoding: .utf8)
    let options = CompileOptions()
    let p = sandboxedProcess(URL(fileURLWithPath: options.texBin).appendingPathComponent("pdflatex"), try options.arguments(),
                             in: dir, texBin: options.texBin, timeout: timeout, environment: environment)
    return (dir, p)
}

/// TeX carries its own CPU limit: a looping render whose parent quit or crashed (so no timeout
/// fires) stops by itself. Before, three such pdflatex were still at full CPU minutes after
/// their parent had exited. Started here exactly as a render starts it, with nobody watching.
/// Also when Hbar inherits a bash function named ulimit (it would replace the builtin).
@Test(arguments: [false, true]) func texLimitsItself(ulimitFunction: Bool) throws {
    var env = ProcessInfo.processInfo.environment
    if ulimitFunction { env["BASH_FUNC_ulimit%%"] = "() { :; }" }
    let (dir, p) = try texJob("\\loop\\iftrue\\repeat", timeout: 1, environment: env)
    defer { try? FileManager.default.removeItem(at: dir) }
    try p.run()
    let pid = p.processIdentifier
    defer { kill(-pid, SIGKILL) } // the test failing must not leave a loop behind
    let start = ContinuousClock.now
    while p.isRunning, ContinuousClock.now - start < .seconds(10) { Thread.sleep(forTimeInterval: 0.05) }
    try #require(!p.isRunning) // terminationReason on a running process raises
    #expect(p.terminationReason == .uncaughtSignal && p.terminationStatus == SIGXCPU)
}

/// Started by something that already set a lower CPU limit (`ulimit -t 5` in a shell before
/// `hbar render`), TeX still runs: raising the limit fails, and TeX keeps the lower one. With
/// `ulimit ... &&` every render failed ("pdflatex failed (exit 1)"), and so did an inherited
/// SHELLOPTS=errexit.
@Test(arguments: [false, true]) func texRunsUnderALowerLimit(errexit: Bool) throws {
    var env = ProcessInfo.processInfo.environment
    if errexit { env["SHELLOPTS"] = "errexit" }
    let (dir, p) = try texJob("x", timeout: 10, environment: env)
    defer { try? FileManager.default.removeItem(at: dir) }
    let inner = [p.executableURL!.path] + (p.arguments ?? [])
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", "ulimit -t 5; exec \"$0\" \"$@\""] + inner
    try p.run()
    p.waitUntilExit()
    #expect(p.terminationStatus == 0)
    #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("eq.pdf").path))
}

/// The reader's scans stay linear: a file of tag openers, or of streams without an endstream,
/// took minutes (each opener or stream searched to the end of the file). From the end, each
/// closer looks back only to the closer before it: one opener before a file of closers would
/// otherwise be searched for from every closer.
@Test func readerScansAreLinear() {
    let opener = Data("<latexit sha1_base64=\"".utf8), closer = Data("</latexit>".utf8)
    let head = Data("%PDF-1.4\n".utf8)
    let openers = head + Data(repeatElement(opener, count: (256 << 10) / opener.count).joined()) + closer
    let streams = head + Data(repeatElement(Data("stream\n".utf8), count: (1 << 20) / 7).joined())
    let closers = head + opener + Data(repeatElement(closer, count: (256 << 10) / closer.count).joined())
    let pair = opener + Data("x\">y".utf8) + closer
    let pairs = head + Data(repeatElement(pair, count: (256 << 10) / pair.count).joined())
    for pdf in [openers, streams, closers, pairs] {
        let start = ContinuousClock.now
        #expect(LaTeXiT.equation(inPDF: pdf) == nil)
        #expect(ContinuousClock.now - start < .seconds(2))
    }
}

/// The log line that sets the scale is the preamble's to fake: a reopened preamble claiming
/// 0pt gave exit 0 and /MediaBox [nan nan inf inf].
@Test func classSizeIsChecked() {
    let pre = "\\documentclass[10pt]{article}\n\\typeout{Preview: Fontsize 0pt}\n"
    #expect(throws: TeXError.self) { try render(Equation(source: "x", preamble: pre)) }
}

/// The page corner is outside the ink (PreviewBorder): it shows the background, or nothing.
@Test func backgroundFillsThePage() throws {
    /// RGBA bytes of the page, 8 pixels per point, row by row.
    func pixels(_ background: RGB?) throws -> [UInt8] {
        let pdf = try render(Equation(source: "x", background: background))
        let page = try #require(CGPDFDocument(CGDataProvider(data: pdf as CFData)!)?.page(at: 1))
        let box = page.getBoxRect(.mediaBox)
        let (w, h) = (Int(box.width * 8), Int(box.height * 8))
        let ctx = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.scaleBy(x: 8, y: 8)
        ctx.drawPDFPage(page)
        return Array(UnsafeBufferPointer(start: ctx.data!.assumingMemoryBound(to: UInt8.self), count: w * h * 4))
    }
    #expect(try Array(pixels(nil).prefix(4)) == [0, 0, 0, 0])
    let orange = try pixels(RGB(red: 1, green: 0.5, blue: 0))
    #expect(orange[0] == 255 && abs(Int(orange[1]) - 128) <= 2 && orange[2] == 0 && orange[3] == 255)
    // the fill sits inside q/Q: TeX's ink stays black, it does not take the fill colour
    #expect(stride(from: 0, to: orange.count, by: 4).map { orange[$0] }.min()! < 40)
    #expect(throws: TeXError.self) { try render(Equation(source: "x", background: RGB(red: .nan, green: 0, blue: 0))) }
}

/// The PNG reopens like the PDF, at 2 pixels per point, on the PDF's background, filled to its
/// edges. Its one text chunk is the render's own tag (not read back from the PDF, where a
/// preamble can plant others), under our keyword: ImageIO does not report text chunks after the
/// image data, so the chunks are walked here.
@Test func pngRoundTrips() throws {
    func export(_ background: RGB?) throws -> (corners: [[UInt8]], props: [CFString: Any]) {
        let eq = Equation(source: "\\int_0^1 x^2\\,dx", fontSize: 24, background: background)
        let pdf = try render(eq)
        let data = try #require(png(fromPDF: pdf, of: eq))
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let box = try #require(CGPDFDocument(CGDataProvider(data: pdf as CFData)!)?.page(at: 1)).getBoxRect(.mediaBox)
        #expect(image.width == Int((box.width * 2).rounded(.up)))
        var eqBack = try #require(LaTeXiT.equation(inPDF: data))
        eqBack.background = background // not restored on reopen (a known limit), as from the PDF
        #expect(eqBack == eq)
        let chunks = try pngChunks(data)
        #expect(chunks.first?.type == "IHDR" && chunks.last?.type == "IEND" && chunks.filter { $0.type == "IEND" }.count == 1)
        let texts = chunks.filter { ["tEXt", "iTXt", "zTXt"].contains($0.type) }
        // keyword, NUL, not compressed, method 0, no language, no translated keyword, the tag
        #expect(texts.map(\.type) == ["iTXt"])
        let text = try #require(texts.first?.data)
        #expect(text.prefix(9) == Data("hbar".utf8) + [0, 0, 0, 0, 0])
        // the render's tag, compared by content: its bytes are not stable (key order)
        let written = try #require(tagPlist(Data(text.dropFirst(9))))
        #expect(written == (try #require(tagPlist(Data(try LaTeXiT.tag(for: eq).utf8)))))
        // bottom-left and top-right pixels
        let corners = try [(0, 0), (image.width - 1, image.height - 1)].map { x, y in
            let ctx = try #require(CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.draw(image, in: CGRect(x: -x, y: -y, width: image.width, height: image.height))
            return Array(UnsafeBufferPointer(start: ctx.data!.assumingMemoryBound(to: UInt8.self), count: 4))
        }
        return (corners, CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:])
    }
    let clear = try export(nil)
    #expect(clear.corners == [[0, 0, 0, 0], [0, 0, 0, 0]])
    // the DPI places the image at the equation's size in points
    #expect(abs((clear.props[kCGImagePropertyDPIWidth] as? Double ?? 0) - 144) < 0.1)
    for orange in try export(RGB(red: 1, green: 0.5, blue: 0)).corners {
        #expect(orange[0] == 255 && abs(Int(orange[1]) - 128) <= 2 && orange[2] == 0 && orange[3] == 255)
    }
    // the longest side stops at 8192 px
    let wide = "%PDF-1.4\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n"
        + "3 0 obj\n<< /Type /Page /Parent 2 0 R /Resources << >> /MediaBox [0 0 16383 10] >>\nendobj\ntrailer\n<< /Size 4 /Root 1 0 R >>\n%%EOF\n"
    let capped = try #require(png(fromPDF: Data(wide.utf8), of: Equation(source: "x")))
    #expect(CGImageSourceCreateImageAtIndex(try #require(CGImageSourceCreateWithData(capped as CFData, nil)), 0, nil)?.width == 8192)
}

/// A tag's plist. Its bytes differ from one call of `tag(for:)` to the next, in one process:
/// Swift orders each dictionary's keys by a seed of its own, and the binary plist follows.
private func tagPlist(_ tag: Data) -> NSDictionary? {
    guard let b64 = String(decoding: tag, as: UTF8.self).firstMatch(of: /">([^<]*)<\/latexit>/)?.1,
          let raw = Data(base64Encoded: String(b64)), raw.count > 4 else { return nil }
    var budget = 1 << 20
    guard let body = LaTeXiT.inflate(raw.dropFirst(4), budget: &budget) else { return nil }
    return try? PropertyListSerialization.propertyList(from: body, format: nil) as? NSDictionary
}

/// A PNG's chunks as (type, data), each one's CRC checked.
private func pngChunks(_ png: Data) throws -> [(type: String, data: Data)] {
    try #require(png.prefix(8) == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
    func number(_ bytes: Data) -> UInt32 { bytes.reduce(UInt32(0)) { $0 << 8 | UInt32($1) } }
    var chunks: [(type: String, data: Data)] = []
    var i = png.startIndex + 8
    while i < png.endIndex {
        try #require(png.endIndex - i >= 12)
        let length = Int(number(png[i..<(i + 4)]))
        try #require(png.endIndex - i - 12 >= length)
        let body = png[(i + 4)..<(i + 8 + length)] // type and data, what the CRC covers
        let crc = body.withUnsafeBytes { UInt32(crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt($0.count))) }
        #expect(crc == number(png[(i + 8 + length)..<(i + 12 + length)]))
        chunks.append((String(decoding: body.prefix(4), as: UTF8.self), Data(body.dropFirst(4))))
        i += 12 + length
    }
    return chunks
}

/// A preamble writes into the PDF that stamp parses (\pdfobj, uncompressed for stamp): a fake
/// page numbered past Int crashed the app, a fake "trailer" became the update's trailer.
@Test func stampIgnoresPreambleObjects() throws {
    let page = "\\documentclass[10pt]{article}\n\\immediate\\pdfobj{<< >>}\\edef\\fakeres{\\the\\pdflastobj}\n"
        + "\\immediate\\pdfobj{(99999999999999999999 0 obj << /Type /Page /Resources \\fakeres\\space 0 R /MediaBox [0 0 1 1] >> endobj)}\n"
    #expect(throws: TeXError.self) { try render(Equation(source: "x", preamble: page)) }

    let trailer = "\\documentclass[10pt]{article}\n\\immediate\\pdfobj{(trailer<< trailer<<)}\n"
    let (tex, _) = try compile(Equation(source: "x", preamble: trailer).document, options: CompileOptions())
    let update = String(decoding: try stamp(tex, scale: 1, tag: "t").dropFirst(tex.count), as: UTF8.self)
    #expect(update.ranges(of: "trailer").count == 1)
}

/// A preamble plants another equation's valid tag in its PDF: the PDF reopened as the planted
/// equation, since the reader took the first tag. The stamp's tag is appended last, so the
/// reader takes the last valid one (pdfobj); stamp refuses a tag in the bytes it writes after
/// its own (page dict, resources, trailer, copied from TeX). Needs pdflatex and lualatex.
@Test func plantedTagIsNotReopened() throws {
    let other = try LaTeXiT.tag(for: Equation(source: "NOT YOURS"))
    let plant = { (line: String) in Equation.defaultPreamble + "\n" + line + "\n\\pdfcompresslevel=0\n" }
    let eq = Equation(source: "x+y", preamble: plant("\\immediate\\pdfobj{(" + other + ")}"))
    let pdf = try render(eq)
    // the planted tag is really in the file, ahead of the stamp's (the last opener; never
    // compared by bytes: a tag's plist orders its keys anew at each call)
    let planted = try #require(pdf.range(of: Data(other.utf8)))
    let own = try #require(pdf.range(of: Data("<latexit sha1_base64=".utf8), options: .backwards))
    #expect(planted.upperBound <= own.lowerBound)
    #expect(LaTeXiT.equation(inPDF: pdf)?.source == "x+y")
    // copied after the stamp's tag: refused, by the guard and not by any other failure
    func refused(_ line: String, _ options: CompileOptions = CompileOptions()) {
        do {
            let pdf = try render(Equation(source: "x+y", preamble: Equation.defaultPreamble + "\n" + line + "\n"), options: options)
            Issue.record("\(line.prefix(24)): rendered, reopens as \(LaTeXiT.equation(inPDF: pdf)?.source ?? "nil")")
        } catch let e as TeXError {
            #expect(e.summary.contains("LaTeXiT tag"), "\(line.prefix(24)): \(e.summary)")
        } catch { Issue.record("\(line.prefix(24)): \(error)") }
    }
    // the closer split by stamp's own trailer edit (it drops /Size and /Prev)
    let split = other.replacingOccurrences(of: "</latexit>", with: "</latex/Size 1it>")
    for line in ["\\pdfpageattr{/Planted (" + other + ")}", "\\pdfpageresources{/Planted (" + other + ")}",
                 "\\pdftrailer{/Planted (" + other + ")}", "\\pdftrailer{/Planted (" + split + ")}"] {
        refused(line)
    }
    // the same through LuaTeX's own primitives
    var lua = CompileOptions()
    lua.engine = .lualatex
    for line in ["\\pdfvariable pageattr{/Planted (" + other + ")}", "\\pdfvariable pageresources{/Planted (" + other + ")}",
                 "\\pdfextension trailer{/Planted (" + other + ")}",
                 "\\pdfextension trailer{/Planted (" + other.replacingOccurrences(of: "</latexit>", with: "</latex/Prev 0it>") + ")}"] {
        refused(line, lua)
    }
    // a fake page (pdfobj) numbered as the stamp's tag object (TeX's /Size + 1): the stamp took
    // its dict for the page and its number for the tag's, so the page was written after the tag
    // and passed for it. The number comes from TeX's own count for this preamble
    let fake = { (n: Int) in
        Equation.defaultPreamble + "\n\\immediate\\pdfobj{<< /ProcSet [/PDF] >>}\\edef\\resobj{\\the\\pdflastobj}\n"
            + "\\immediate\\pdfobj{(x) \(n) 0 obj << /Type /Page /MediaBox [0 0 10 10] /Resources \\resobj\\space 0 R /Contents 1 0 R /Planted (" + other + ") >>}\n"
    }
    let probe = Equation(source: "x+y", preamble: fake(900))
    let (before, after) = probe.wrapping()
    let (raw, _) = try compile(before + probe.source + after, options: CompileOptions())
    let text = String(decoding: raw, as: Unicode.ASCII.self)
    let lastTrailer = try #require(text.range(of: "trailer", options: .backwards))
    let size = try #require(text[lastTrailer.lowerBound...].firstMatch(of: /\/Size\s+(\d+)/).flatMap { Int($0.output.1) })
    do {
        let pdf = try render(Equation(source: "x+y", preamble: fake(size + 1)))
        #expect(LaTeXiT.equation(inPDF: pdf)?.source == "x+y", "a page numbered as the stamp's tag object")
    } catch let e as TeXError {
        #expect(e.summary.contains("no page"), "\(e.summary)")
    }
}

/// The reader tries each tag from the end: a stray closer or a broken tag after a valid one,
/// and a stray opener just before it, leave the valid one readable.
@Test func readerSkipsBrokenTagsAroundAValidOne() throws {
    let tag = Data(try LaTeXiT.tag(for: Equation(source: "x+y")).utf8)
    let opener = Data("<latexit sha1_base64=\"".utf8), closer = Data("</latexit>".utf8)
    for (name, data) in [("stray closer after", tag + closer),
                         ("broken tag after", tag + opener + Data("x\">y".utf8) + closer),
                         ("stray opener before", opener + tag)] {
        #expect(LaTeXiT.equation(inPDF: Data("%PDF-1.4\n".utf8) + data)?.source == "x+y", "\(name)")
    }
}

/// stamp's scans stay linear on what a preamble writes into the PDF: a run of digits before
/// the page (\pdfobj) took 35 s per render at 64K digits, unclosed `[` in the page dict
/// (\pdfpageattr) 63 s at 16K, untouched by TeX's timeout. 2^k copies from a \loop. Needs pdflatex.
@Test func stampScansAreLinear() throws {
    let doubled = { (piece: String, k: Int, use: String) in
        "\\documentclass[10pt]{article}\n\\newcount\\hbarn \\def\\hbard{\(piece)}\\hbarn=0\n"
            + "\\loop\\edef\\hbard{\\hbard\\hbard}\\advance\\hbarn1 \\ifnum\\hbarn<\(k) \\repeat\n\(use)\n"
    }
    for pre in [doubled("1", 15, "\\immediate\\pdfobj{\\hbard}"), doubled("/ArtBox[", 13, "\\pdfpageattr\\expandafter{\\hbard}")] {
        let start = ContinuousClock.now
        _ = try render(Equation(source: "x", preamble: pre))
        #expect(ContinuousClock.now - start < .seconds(3))
    }
}

/// The update check compares a tag from the network with this build: by numbers, not as text
/// ("0.10" < "0.9" as strings), and refuses anything that is not a version.
@Test func releaseTagsCompareAsVersions() {
    #expect(isNewer("v0.10.0", than: "0.9.1") == true)
    #expect(isNewer("v1.0", than: "0.9.9") == true)
    #expect(isNewer("v0.3.1", than: "0.3.1") == false)
    #expect(isNewer("0.3.0", than: "0.3.1") == false)
    #expect(isNewer("v0.3.1.1", than: "0.3.1") == true)
    for junk in ["", "v", "latest", "v0.3.x", "v0..1", "v0.-1", "v+1.0", "v99999999999999999999"] {
        #expect(isNewer(junk, than: "0.3.1") == nil, "\(junk)")
    }
}
