import Foundation
import HbarCore

let usage = """
    usage: hbar render [--mode display|inline|text|align] [--size PT] [--preamble FILE]
                       [--engine pdflatex|lualatex|xelatex] [-o OUT.pdf] SOURCE
           hbar repair [--mode MODE] [--preamble FILE] [--engine ENGINE] SOURCE
           hbar source FILE.pdf
           hbar --version
    SOURCE '-' reads stdin. OUT defaults to equation.pdf. repair needs Apple Intelligence
    (macOS 26+) and prints a source that compiles, from rules or from the model, or two
    separated by a line OR when the source reads two ways; check it before using it.
    """

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write(Data((msg + "\n").utf8))
    exit(1)
}

var args = Array(CommandLine.arguments.dropFirst())
guard !args.isEmpty else { fail(usage) }
let command = args.removeFirst()

@MainActor func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name) else { return nil }
    guard i + 1 < args.count else { fail("\(name) needs a value") }
    defer { args.removeSubrange(i...(i + 1)) }
    return args[i + 1]
}

/// The options render and repair share, then the source (the one argument left).
@MainActor func equationAndOptions() -> (Equation, CompileOptions) {
    var eq = Equation(source: "")
    if let m = option("--mode") {
        guard let mode = Mode.allCases.first(where: { "\($0)" == m }) else { fail("unknown mode \(m)") }
        eq.mode = mode
    }
    if let s = option("--size") {
        guard let size = Double(s), size > 0 else { fail("bad size \(s)") }
        eq.fontSize = size
    }
    if let p = option("--preamble") {
        guard let text = try? String(contentsOfFile: p, encoding: .utf8) else { fail("cannot read \(p)") }
        eq.preamble = text
    }
    var options = CompileOptions()
    if let e = option("--engine") {
        guard let engine = Engine(rawValue: e) else { fail("unknown engine \(e)") }
        options.engine = engine
    }
    return (eq, options)
}

@MainActor func readSource() -> String {
    guard args.count == 1 else { fail(usage) }
    return args[0] == "-" ? String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) : args[0]
}

switch command {
case "render":
    let (blank, options) = equationAndOptions()
    var eq = blank
    let out = option("-o") ?? "equation.pdf"
    eq.source = readSource()
    do {
        try render(eq, options: options).write(to: URL(fileURLWithPath: out))
    } catch {
        fail("\(error)")
    }
case "repair":
    let (blank, options) = equationAndOptions()
    var eq = blank
    eq.source = readSource()
    // as in the app: no Apple Intelligence, no repair, rules included
    if let reason = Repair.unavailableReason { fail(reason) }
    let error: TeXError
    do {
        let unresolved = try renderReporting(eq, options: options).unresolved
        // compiles; references that print ?? are the one thing left to offer
        if !unresolved.isEmpty, let p = await Repair.withoutReferences(eq, keys: unresolved, options: options) {
            print(p.equation.source)
        } else {
            print(eq.source)
        }
        exit(0)
    } catch let e as TeXError {
        error = e
    } catch {
        fail("\(error)")
    }
    guard Repair.canTry(eq, error: error) else { fail("not an error in the source:\n\(error.summary)") }
    do {
        let proposals = try await Repair.propose(for: eq, error: error, options: options)
        guard !proposals.isEmpty else { fail("no repair that compiles; TeX said:\n\(error.summary)") }
        print(proposals.map(\.equation.source).joined(separator: "\nOR\n"))
    } catch {
        fail("repair failed: \(error.localizedDescription)")
    }
case "source":
    guard args.count == 1, let pdf = FileManager.default.contents(atPath: args[0]) else { fail(usage) }
    guard let eq = LaTeXiT.equation(inPDF: pdf) else { fail("no equation metadata in \(args[0])") }
    print(eq.source)
case "--version":
    print("hbar \(version)")
default:
    fail(usage)
}
