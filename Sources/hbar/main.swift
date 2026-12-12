import Foundation
import HbarCore

let usage = """
    usage: hbar render [--mode display|inline|text|align] [--size PT] [--preamble FILE]
                       [--engine pdflatex|lualatex|xelatex] [-o OUT.pdf] SOURCE
           hbar source FILE.pdf
           hbar --version
    SOURCE '-' reads stdin. OUT defaults to equation.pdf.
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

switch command {
case "render":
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
    let out = option("-o") ?? "equation.pdf"
    guard args.count == 1 else { fail(usage) }
    eq.source = args[0] == "-" ? String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self) : args[0]
    do {
        try render(eq, options: options).write(to: URL(fileURLWithPath: out))
    } catch {
        fail("\(error)")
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
