import CryptoKit
import Foundation
import zlib

/// LaTeXiT 2.16.6's embedded metadata, read from a real export (experiments/fixtures):
///   <latexit sha1_base64="H">B</latexit>
///   B = base64(u32 big-endian length || zlib(binary plist)),  H = base64(sha1(B))
public enum LaTeXiT {
    public static func tag(for eq: Equation) throws -> String {
        // Keys LaTeXiT reads back (LatexitEquation.m); ink colour fixed until we support it. A
        // transparent page says white, as LaTeXiT's own transparent exports do (experiments/fixtures).
        let plist: [String: Any] = [
            "source": eq.source, "preamble": eq.preamble, "type": String(eq.mode.rawValue),
            "magnification": eq.fontSize, "baseline": 0.0, "title": "",
            "color": "0.000000 0.000000 0.000000 1.000000", "bkColor": (eq.background ?? .white).components + " 1.000000",
            "version": "hbar \(version)",
        ]
        let body = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        let length = withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) }
        let b = (length + deflate(body)).base64EncodedString()
        let h = Data(Insecure.SHA1.hash(data: Data(b.utf8))).base64EncodedString()
        return "<latexit sha1_base64=\"\(h)\">\(b)</latexit>"
    }

    /// The equation embedded in a PDF, or nil. Scans the raw bytes (the last valid tag: Hbar's
    /// stamp appends its own uncompressed, after TeX's bytes), then the Flate streams one at a
    /// time until one holds a tag (LaTeXiT compresses its content stream): PDFKit's text
    /// extraction does not return the 1e-6-scaled tag. The PDF is untrusted (pasted, dropped):
    /// bytes are searched before any String is made, and inflating stops at `streamLimit` per
    /// stream and `totalLimit` overall. A PNG from `png(fromPDF:of:)` reads here too: its tag
    /// sits uncompressed in the raw bytes.
    public static func equation(inPDF pdf: Data, streamLimit: Int = 16 << 20, totalLimit: Int = 128 << 20) -> Equation? {
        if let eq = lastTag(in: pdf) { return eq }
        var left = totalLimit
        var i = pdf.startIndex
        while left > 0, let r = pdf.range(of: Data("stream".utf8), in: i..<pdf.endIndex) {
            var start = r.upperBound
            if start < pdf.endIndex, pdf[start] == 13 { start += 1 }
            guard start < pdf.endIndex, pdf[start] == 10 else {
                i = r.upperBound
                continue
            }
            // none after this stream means none after the later ones either
            guard let end = pdf.range(of: Data("endstream".utf8), in: start..<pdf.endIndex) else { break }
            i = end.upperBound
            let cap = min(streamLimit, left)
            var budget = cap
            let stream = inflate(pdf[(start + 1)..<end.lowerBound], budget: &budget)
            left -= cap - budget
            if let stream, let eq = lastTag(in: stream) { return eq }
        }
        return nil
    }

    private static let open = Data("<latexit sha1_base64=\"".utf8), close = Data("</latexit>".utf8)

    /// The last `<latexit sha1_base64="H">B</latexit>` in `data` whose checksum and body decode:
    /// the stamp appends its tag after TeX's bytes and refuses a tag in what it writes after it,
    /// so a tag a preamble wrote (`\pdfobj`, `\pdfpageattr`, ...) never wins.
    static func lastTag(in data: Data) -> Equation? {
        // from the end: a closer, the closer before it, then the last opener between the two,
        // so each byte is read a bounded number of times (per opener up to the closer, a file
        // of openers took minutes)
        guard var c = data.range(of: close, options: .backwards) else { return nil }
        while true {
            let previous = data.range(of: close, options: .backwards, in: data.startIndex..<c.lowerBound)
            if let o = data.range(of: open, options: .backwards, in: (previous?.upperBound ?? data.startIndex)..<c.lowerBound) {
                let inner = String(decoding: data[o.upperBound..<c.lowerBound], as: UTF8.self)
                if let q = inner.range(of: "\">"),
                   let eq = decode(sha: String(inner[..<q.lowerBound]), b64: String(inner[q.upperBound...])) { return eq }
            }
            guard let previous else { return nil }
            c = previous
        }
    }

    static func decode(sha: String, b64: String) -> Equation? {
        var budget = 16 << 20
        guard Data(Insecure.SHA1.hash(data: Data(b64.utf8))).base64EncodedString() == sha,
              let raw = Data(base64Encoded: b64), raw.count > 4,
              let body = inflate(raw.dropFirst(4), budget: &budget),
              body.count == raw.prefix(4).reduce(0, { $0 << 8 | Int($1) }),
              let plist = try? PropertyListSerialization.propertyList(from: body, format: nil) as? [String: Any],
              let source = plist["source"] as? String
        else { return nil }
        // type is a string in 2.16.6 exports; LaTeXiT also accepts a number
        let type = (plist["type"] as? NSNumber)?.intValue ?? (plist["type"] as? String).flatMap { Int($0) }
        // untrusted: nan would make every Equation comparison unequal, inf a broken MediaBox
        let size = (plist["magnification"] as? NSNumber)?.doubleValue ?? 36
        return Equation(
            source: source,
            preamble: plist["preamble"] as? String ?? Equation.defaultPreamble,
            // ponytail: eqnarray (3) and auto (5) fall back to text; map them if they show up
            mode: type.flatMap(Mode.init) ?? .text,
            fontSize: size.isNaN ? 36 : min(max(size, Equation.sizes.lowerBound), Equation.sizes.upperBound))
    }

    static func deflate(_ data: Data) -> Data {
        var len = compressBound(uLong(data.count))
        var out = Data(count: Int(len))
        let status = out.withUnsafeMutableBytes { o in
            data.withUnsafeBytes { i in
                compress2(o.bindMemory(to: Bytef.self).baseAddress, &len,
                          i.bindMemory(to: Bytef.self).baseAddress, uLong(data.count), Z_BEST_COMPRESSION)
            }
        }
        precondition(status == Z_OK, "compress2 failed: \(status)")
        return out.prefix(Int(len))
    }

    /// zlib-wrapped inflate; nil on corrupt or truncated input, or once the output passes
    /// `budget`. Takes what it produced off `budget` either way (pasted PDFs are untrusted).
    static func inflate(_ input: Data, budget: inout Int) -> Data? {
        var s = z_stream()
        guard inflateInit_(&s, zlibVersion(), Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { inflateEnd(&s) }
        var out = Data()
        defer { budget -= out.count }
        var buf = [UInt8](repeating: 0, count: 1 << 16)
        let limit = budget
        return Data(input).withUnsafeBytes { src -> Data? in
            s.next_in = UnsafeMutablePointer(mutating: src.bindMemory(to: Bytef.self).baseAddress)
            s.avail_in = uInt(src.count)
            while true {
                let status = buf.withUnsafeMutableBufferPointer { b in
                    s.next_out = b.baseAddress
                    s.avail_out = uInt(b.count)
                    return zlib.inflate(&s, Z_NO_FLUSH)
                }
                out.append(buf, count: buf.count - Int(s.avail_out))
                if status == Z_STREAM_END { return out }
                if status != Z_OK || out.count > limit { return nil }
            }
        }
    }
}
