import AppKit
import HbarCore
import SwiftUI

/// Winc's "Rice Paper" light palette (github.com/DEEIX-AI/Winc, commit 6000427,
/// crates/winc-app/src/theme/winc.rs, WINC_PAPER_TOKENS). Linen Veil is VEIL_LINEN_TOKENS in veil.rs.
enum Theme {
    static let frame = Color(hex: 0xEAE6DE)
    static let card = Color(hex: 0xF7F4EE)
    static let text = Color(hex: 0x2A2824)
    static let textMuted = Color(hex: 0x5F5A52)
    static let textDim = Color(hex: 0x9C968C)
    static let accent = Color(hex: 0x2A62C8)
    static let selection = Color(hex: 0xD6E0EE)
    static let error = Color(hex: 0xBB3434)

    /// Winc's syntax slots: keyword, type, number, comment, function.
    static func syntax(_ kind: LaTeXSyntax.Kind) -> Color {
        switch kind {
        case .command: Color(hex: 0x9C3934)
        case .environment: Color(hex: 0x12607E)
        case .number: Color(hex: 0x542D96)
        case .comment: Color(hex: 0x6A665E)
        case .math: Color(hex: 0x0954C0)
        case .bracket: textMuted
        }
    }

    /// UI and editors in Maple Mono; hints in its Light Italic.
    static let ui = Font.custom("Maple Mono", size: 12)
    static let hint = Font.custom("MapleMono-Italic_Light-Italic", size: 12)
    /// Status under a setting (warnings, refusals): plain, smaller than the UI text.
    static let note = Font.custom("Maple Mono", size: 11)
    // NSFont is immutable, so sharing across isolation is safe; it is just not marked Sendable
    nonisolated(unsafe) static let code = NSFont(name: "Maple Mono", size: 13) ?? .monospacedSystemFont(ofSize: 13, weight: .regular)
    nonisolated(unsafe) static let codeItalic = NSFontManager.shared.convert(code, toHaveTrait: .italicFontMask)
}

private extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
