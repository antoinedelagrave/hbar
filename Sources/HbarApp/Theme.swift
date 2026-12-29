import AppKit
import HbarCore
import SwiftUI

/// The system's semantic colours (HIG Color > System colors), which follow Dark Mode and Increase
/// Contrast. The panel itself is glass (AppDelegate.backdrop); the cards on it are the system's
/// text background. Only the editors' syntax colours and the error red are custom (below).
enum Theme {
    static let card = Color(nsColor: .textBackgroundColor)
    /// The cards' edge (HIG Color, "separatorColor"): over a white window the glass is nearly
    /// white too, and a white card without it disappears.
    static let border = Color(nsColor: .separatorColor)
    static let text = Color(nsColor: .labelColor)
    static let textMuted = Color(nsColor: .secondaryLabelColor)
    /// Hints standing in for empty content (HIG: "A placeholder string in a control or text view").
    static let placeholder = Color(nsColor: .placeholderTextColor)
    /// Decoration only (grips, tracks, outlines), never text: too faint to read.
    static let textDim = Color(nsColor: .tertiaryLabelColor)
    static let selection = Color(nsColor: .selectedTextBackgroundColor)
    /// Under the pointer (Hover): the system fill for medium shapes, translucent, so it works
    /// on the cards and on the glass alike.
    static let hover = Color(nsColor: .tertiarySystemFill)
    /// Harvard crimson in light mode, a lighter rose in dark (crimson is 2.2:1 on the dark
    /// text background): both above 4.5:1 on the cards and the glass, where systemRed falls to
    /// 3.2:1 in light mode.
    static let error = Color(nsColor: errorRed)
    /// A fix the error box offers (the green of Antidote's corrections): on its own 10% cell,
    /// 5.1:1 in light mode (systemGreen is 2.2:1 on white), 6.8:1 in dark (on #1E1E1E).
    static let fix = Color(nsColor: fixGreen)
    /// The same green for layers: the squiggle turns it as the fix lands.
    static let fixGreen = adaptive(light: 0x2B7330, dark: 0x81C784)
    /// Under the source TeX stopped at: a line in the error red, which keeps 4.5:1 on the cards
    /// (3:1 is the bar for a mark that is not text) and leaves the token's own colour alone.
    static let errorLine = errorRed
    /// Behind that source while the pointer is on it or its box is open: the error red at 15%,
    /// lighter than the 20% where every syntax colour still kept 4.5:1 (b7ef46f).
    static let errorSpan = errorRed.withAlphaComponent(0.15)
    private static let errorRed = adaptive(light: 0xA51C30, dark: 0xE0707C)

    /// Winc's syntax slots (keyword, type, number, comment, function; brackets in its muted text):
    /// "Rice Paper" in light mode, "Night" in dark (github.com/DEEIX-AI/Winc, commit 6000427,
    /// crates/winc-app/src/theme/winc.rs, WINC_PAPER_TOKENS and WINC_NIGHT_TOKENS). Winc picks
    /// them for at least 6:1 (comments 4.5:1), so Increase Contrast gets the same values.
    static func syntax(_ kind: LaTeXSyntax.Kind) -> NSColor {
        switch kind {
        case .command: command
        case .environment: environment
        case .number: number
        case .comment: comment
        case .math: math
        case .bracket: bracket
        }
    }
    private static let command = adaptive(light: 0x9C3934, dark: 0xD7915C)
    private static let environment = adaptive(light: 0x12607E, dark: 0x6DDAD6)
    private static let number = adaptive(light: 0x542D96, dark: 0xC28EC4)
    private static let comment = adaptive(light: 0x6A665E, dark: 0x7F8796)
    private static let math = adaptive(light: 0x0954C0, dark: 0x6FB7F0)
    private static let bracket = adaptive(light: 0x5F5A52, dark: 0x959CA8)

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

/// Resolved at each draw, so text already in an editor recolours when the appearance changes.
private func adaptive(light: UInt32, dark: UInt32) -> NSColor {
    func srgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
    let (l, d) = (srgb(light), srgb(dark))
    return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? d : l }
}

extension View {
    /// A card: the system text background, edged in the separator colour.
    func cardBackground(radius: Double) -> some View {
        modifier(Card(radius: radius))
    }
}

/// The edge is one device pixel: half a point on Retina, a point at 1x, where half a point
/// smears over two pixels and the card fades into a white window behind the glass.
private struct Card: ViewModifier {
    let radius: Double
    @Environment(\.displayScale) private var scale

    func body(content: Content) -> some View {
        content
            .background(Theme.card, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.border, lineWidth: 1 / max(1, scale)))
    }
}
