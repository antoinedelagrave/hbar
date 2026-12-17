import AppKit
import HbarCore
import SwiftUI

/// Winc's "Rice Paper" light palette (github.com/DEEIX-AI/Winc, commit 6000427,
/// crates/winc-app/src/theme/winc.rs, WINC_PAPER_TOKENS). Linen Veil is VEIL_LINEN_TOKENS in veil.rs.
/// The panel itself is glass (AppDelegate.backdrop); the cards on it are the system's text background.
enum Theme {
    static let card = Color(nsColor: .textBackgroundColor)
    /// The cards' edge (HIG Color, "separatorColor"): over a white window the glass is nearly
    /// white too, and a white card without it disappears.
    static let border = Color(nsColor: .separatorColor)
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

    /// System font, in the macOS text styles (HIG Typography > Specifications): Body for the
    /// UI and, in italic, for hints (regular weight: the HIG advises against Light), Subheadline
    /// for status notes, Headline for section titles.
    static let ui = Font.body
    static let hint = Font.body.italic()
    /// Status under a setting (warnings, refusals): plain, smaller than the UI text.
    static let note = Font.subheadline
    static let section = Font.headline
    /// Editors: the user's fixed-pitch font (HIG Typography > macOS, "Monospaced document
    /// text"; Menlo unless NSFixedPitchFont says otherwise, read at launch) at the system size,
    /// 13 pt like Body: AppKit's default user size, 11, is under the HIG's macOS default.
    // NSFont is immutable, so sharing across isolation is safe; it is just not marked Sendable
    nonisolated(unsafe) static let code = NSFont.userFixedPitchFont(ofSize: NSFont.systemFontSize) ?? .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    nonisolated(unsafe) static let codeItalic = NSFontManager.shared.convert(code, toHaveTrait: .italicFontMask)
}

private extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

extension View {
    /// A card: the system text background, edged in the separator colour.
    func cardBackground(radius: Double) -> some View {
        background(Theme.card, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.border, lineWidth: 1))
    }
}
