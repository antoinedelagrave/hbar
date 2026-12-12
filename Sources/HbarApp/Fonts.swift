import CoreText
import Foundation

/// Installed fonts, read once at launch off the main thread, so the settings menus open
/// instantly.
struct FontCatalog: Sendable {
    struct MathFont: Hashable, Sendable {
        let family: String
        /// What \setmathfont gets: the .otf file name for TeX Live fonts (both engines find
        /// those by file, not always by name), the family name for system-only fonts.
        let tex: String
    }

    let text: [String]
    let math: [MathFont]

    func mathFamily(tex: String) -> String? { math.first { $0.tex == tex }?.family }

    static func load(texBin: String) -> FontCatalog {
        // CoreText, not NSFontManager: this runs off the main thread
        let families = (CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? [])
            .filter { !$0.hasPrefix(".") } // hidden system UI families
            .sorted()
        var math: [String: MathFont] = [:]
        // TeX Live first: OpenType math fonts there are what TeX finds most reliably
        for (family, file) in texLiveMathFonts(texBin: texBin) where math[family] == nil {
            math[family] = MathFont(family: family, tex: file)
        }
        for family in families where math[family] == nil && hasMathTable(CTFontCreateWithName(family as CFString, 12, nil)) {
            math[family] = MathFont(family: family, tex: family)
        }
        let mathNames = Set(math.keys)
        return FontCatalog(text: families.filter { !mathNames.contains($0) },
                           math: math.values.sorted { $0.family < $1.family })
    }

    private static func hasMathTable(_ font: CTFont) -> Bool {
        CTFontCopyTable(font, CTFontTableTag(kCTFontTableMATH), []) != nil
    }

    /// (family, file) for OpenType math fonts under TEXMFDIST. Only files named *math*
    /// are opened (56 of 2730 here), then checked for a MATH table; the regular weight wins.
    private static func texLiveMathFonts(texBin: String) -> [(String, String)] {
        guard let dist = kpsewhich(texBin: texBin, ["-var-value", "TEXMFDIST"]),
              let walker = FileManager.default.enumerator(at: URL(fileURLWithPath: dist).appendingPathComponent("fonts/opentype"),
                                                          includingPropertiesForKeys: nil)
        else { return [] }
        let weights = ["bold", "light", "thin", "medium", "black", "semibold", "book", "sansbold"]
        var found: [(family: String, file: String)] = []
        for case let url as URL in walker where url.pathExtension.lowercased() == "otf"
            && url.lastPathComponent.lowercased().contains("math") {
            guard let d = (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])?.first else { continue }
            let font = CTFontCreateWithFontDescriptor(d, 12, nil)
            if hasMathTable(font) { found.append((CTFontCopyFamilyName(font) as String, url.lastPathComponent)) }
        }
        let rank = { (file: String) -> Int in
            let f = file.lowercased()
            return f.contains("regular") ? 0 : weights.contains(where: f.contains) ? 2 : 1
        }
        return found.sorted { rank($0.file) < rank($1.file) }.map { ($0.family, $0.file) }
    }

    private static func kpsewhich(texBin: String, _ args: [String]) -> String? {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: texBin).appendingPathComponent("kpsewhich")
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let out = pipe.fileHandleForReading.readDataToEndOfFile() // small output: no pipe deadlock
        p.waitUntilExit()
        let s = String(decoding: out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return p.terminationStatus == 0 && !s.isEmpty ? s : nil
    }
}
