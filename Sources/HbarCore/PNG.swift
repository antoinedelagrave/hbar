import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import zlib

/// The rendered equation as a PNG, `scale` pixels per point, for apps that take no PDF. Drawn
/// from the finished PDF, so the background is the PDF's. `eq` is the equation that PDF was
/// rendered from: its tag goes in an uncompressed iTXt chunk, written from `eq` rather than
/// read back from the PDF (a preamble can plant tags there, and a crafted one is slow to scan).
/// `LaTeXiT.equation(inPDF:)` finds it in the raw bytes, so a dropped PNG reopens like a PDF.
/// The keyword is ours, not Description, which Keynote shows as alt text.
public func png(fromPDF pdf: Data, of eq: Equation, scale: Double = 2) -> Data? {
    guard scale.isFinite, scale > 0, let provider = CGDataProvider(data: pdf as CFData),
          let page = CGPDFDocument(provider)?.page(at: 1)
    else { return nil }
    let box = page.getBoxRect(.mediaBox)
    // the longest side stops at 8192 px: a 1000 pt equation at 2x would take gigabytes
    let s = min(scale, 8192 / max(box.width, box.height, 1))
    let (w, h) = (Int((box.width * s).rounded(.up)), Int((box.height * s).rounded(.up)))
    guard w > 0, h > 0,
          let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    // the page fills the rounded-up pixels: scaled by s alone, a background left its top row
    // and right column half transparent
    ctx.scaleBy(x: Double(w) / box.width, y: Double(h) / box.height)
    ctx.translateBy(x: -box.minX, y: -box.minY)
    ctx.drawPDFPage(page)
    let out = NSMutableData()
    guard let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)
    else { return nil }
    // the DPI places the image at the equation's size in points
    CGImageDestinationAddImage(dest, image, [kCGImagePropertyDPIWidth: 72 * s, kCGImagePropertyDPIHeight: 72 * s] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { return nil }
    let png = out as Data
    let end = Data([0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82]) // IEND
    guard png.suffix(12) == end, let tag = try? LaTeXiT.tag(for: eq) else { return png }
    // iTXt: keyword, NUL, not compressed, method 0, no language, no translated keyword, text
    let chunk = Data("iTXt".utf8) + Data("hbar".utf8) + [0, 0, 0, 0, 0] + Data(tag.utf8)
    let crc = chunk.withUnsafeBytes { UInt32(crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt($0.count))) }
    let length = withUnsafeBytes(of: UInt32(chunk.count - 4).bigEndian) { Data($0) }
    return png.dropLast(12) + length + chunk + withUnsafeBytes(of: crc.bigEndian) { Data($0) } + end
}
