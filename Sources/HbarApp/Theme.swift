import AppKit
import HbarCore
import SwiftUI

/// The system's semantic colours (HIG Color > System colors), which follow Dark Mode and Increase
/// Contrast. The panel itself is glass (AppDelegate.backdrop); each editor card takes its colour
/// scheme's background (EditorScheme). Only the schemes' colours and the error red are custom.
enum Theme {
    static let card = Color(nsColor: .textBackgroundColor)
    /// The cards' edge (HIG Color, "separatorColor"): over a white window the glass is nearly
    /// white too, and a white card without it disappears.
    static let border = Color(nsColor: .separatorColor)
    static let text = Color(nsColor: .labelColor)
    static let textMuted = Color(nsColor: .secondaryLabelColor)
    /// Hints standing in for empty content (HIG: "A placeholder string in a control or text view").
    static let placeholder = Color(nsColor: .placeholderTextColor)
    /// Decoration only (grips, tracks, outlines), never text: too faint to read. One exception
    /// for its colour, tertiaryLabelColor: the editors' line numbers (LineNumbers), drawn beside
    /// the text they number.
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
    /// The same green as an NSColor: the span a repair wrote flashes in it (CodeEditor's flash).
    static let fixGreen = adaptive(light: 0x2B7330, dark: 0x81C784)
    /// Under the source TeX stopped at: a line in the error red, which keeps 4.5:1 on the cards
    /// (3:1 is the bar for a mark that is not text) and leaves the token's own colour alone.
    static let errorLine = errorRed
    /// Behind that source while the pointer is on it or its box is open: the error red at 15%,
    /// lighter than the 20% where every Winc syntax colour still kept 4.5:1 (b7ef46f); schemes
    /// already near that bar on their own background drop below it (Xcode's comments).
    static let errorSpan = errorRed.withAlphaComponent(0.15)
    private static let errorRed = adaptive(light: 0xA51C30, dark: 0xE0707C)

    /// System font, in the macOS text styles (HIG Typography > Specifications): Body for the
    /// UI and for hints, Subheadline for status notes, Headline for section titles.
    static let ui = Font.body
    static let hint = Font.body
    /// The symbol over a hint in an empty box: a text style (HIG typography.md:40) in Regular, the
    /// weight of the text under it (sf-symbols.md:46); the view adds the large symbol scale.
    static let hintSymbol = Font.largeTitle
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

/// The editors' colours, picked in General: each scheme's light set in light mode, its dark set
/// in dark (no appearance switch of Hbar's own, HIG dark-mode.md:9), on its own background.
/// Colours: background, text, then command = keyword, environment = type, number, comment,
/// math = function, bracket = punctuation.bracket, as each source names them. Values as
/// published, so most schemes keep 4.5:1 (accessibility.md:28) in some slots only: Winc and
/// GitHub keep it in all, Xcode (the default) all but its dark comments (3.7:1).
struct EditorScheme: Hashable, Identifiable {
    let name: String
    var id: String { name }
    /// Background, text, command, environment, number, comment, math, bracket.
    private let colours: [NSColor]

    private init(_ name: String, light: [UInt32], dark: [UInt32]) {
        precondition(light.count == 8 && dark.count == 8, name)
        self.name = name
        colours = zip(light, dark).map { adaptive(light: $0, dark: $1) }
    }

    static func == (a: Self, b: Self) -> Bool { a.name == b.name }
    func hash(into hasher: inout Hasher) { hasher.combine(name) }

    var background: NSColor { colours[0] }
    var text: NSColor { colours[1] }

    func syntax(_ kind: LaTeXSyntax.Kind) -> NSColor {
        switch kind {
        case .command: colours[2]
        case .environment: colours[3]
        case .number: colours[4]
        case .comment: colours[5]
        case .math: colours[6]
        case .bracket: colours[7]
        }
    }

    /// Saved by name; none saved (a new install) or a name no longer listed: Xcode's.
    static func named(_ name: String?) -> Self { all.first { $0.name == name } ?? standard }
    static let standard = all[0]

    /// The default (the colours of the Mac's own code editor), then Winc, Kaku and Everforest, then the rest by name.
    static let all = [
        // Xcode 27.3's "Default (Light)" and "Default (Dark)" (DVTUserInterfaceKit's .xccolortheme,
        // read as sRGB): keyword, declaration.type, number, comment, identifier.function, plain
        // (black and white at 85% over the background).
        Self("Xcode", light: [0xFFFFFF, 0x262626, 0x9B2393, 0x0B4F79, 0x1C00CF, 0x5D6C79, 0x326D74, 0x262626],
             dark: [0x1F1F24, 0xDDDDDE, 0xFC5FA3, 0x5DD8FF, 0xD0BF69, 0x6C7986, 0x67B7A4, 0xDDDDDE]),
        // "Winc Rice Paper" and "Winc Distant Hills" (winc-paper, winc-slate), the editor card
        // and syntax tokens (github.com/DEEIX-AI/Winc at ac11a3b, crates/winc-theme/src/winc.rs,
        // WINC_PAPER_TOKENS, WINC_SLATE_TOKENS); brackets in its muted text.
        Self("Winc", light: [0xF7F4EE, 0x2A2824, 0x9C3934, 0x12607E, 0x542D96, 0x6A665E, 0x0954C0, 0x5F5A52],
             dark: [0x252930, 0xCED3DB, 0xDB9763, 0x72DCD8, 0xC895CA, 0x8A92A0, 0x76BCF2, 0x99A0AC]),
        // Kaku Light and Kaku Dark, terminal palettes (github.com/tw93/Kaku at 9dd0c69,
        // assets/macos/Kaku.app/Contents/Resources/kaku.lua): no syntax roles of their own, so
        // by ANSI colour: magenta, cyan, yellow, bright black (Kaku's comments), blue, white.
        Self("Kaku", light: [0xFFFCF0, 0x100F0F, 0xA02F6F, 0x1C6C66, 0x8E6B02, 0x6F6E69, 0x205EA6, 0x575653],
             dark: [0x15141B, 0xD5D4D6, 0x8E6AD9, 0x58D8AD, 0xDAAE76, 0x6D6D6D, 0x68AFDA, 0xD5D4D6]),
        // "Everforest Light Hard (material)" and "Everforest Dark Medium (regular)", Zed's
        // Everforest 0.2.0 (github.com/albertsko/zed-everforest).
        Self("Everforest", light: [0xFFFBEF, 0x5C6A72, 0xF85552, 0xDFA000, 0xDF69BA, 0x939F91, 0x8DA101, 0x5C6A72],
             dark: [0x2D353B, 0xD3C6AA, 0xE67E80, 0xDBBC7F, 0xD699B6, 0x859289, 0xA7C080, 0xD3C6AA]),
        // "Ayu Light" and "Ayu Dark", Zed's built-in (zed-industries/zed at a83ce67, assets/themes).
        Self("Ayu", light: [0xFCFCFC, 0x5C6166, 0xFA8D3E, 0x389EE6, 0xA37ACC, 0xABB0B6, 0xF2AD48, 0x73777B],
             dark: [0x0D1016, 0xBFBDB6, 0xFF8F3F, 0x59C2FF, 0xD2A6FF, 0x5C6773, 0xFFB353, 0xA6A5A0]),
        // Latte and Mocha (github.com/catppuccin/palette), roles from Catppuccin's style guide:
        // keyword mauve, types yellow, numbers peach, comments and braces overlay 2, functions blue.
        Self("Catppuccin", light: [0xEFF1F5, 0x4C4F69, 0x8839EF, 0xDF8E1D, 0xFE640B, 0x7C7F93, 0x1E66F5, 0x7C7F93],
             dark: [0x1E1E2E, 0xCDD6F4, 0xCBA6F7, 0xF9E2AF, 0xFAB387, 0x9399B2, 0x89B4FA, 0x9399B2]),
        // Primer 11.10.1's prettylights tokens, GitHub's code colours (@primer/primitives,
        // functional/themes light and dark): keyword, variable, constant, comment, entity, fg.
        Self("GitHub", light: [0xFFFFFF, 0x1F2328, 0xCF222E, 0x953800, 0x0550AE, 0x59636E, 0x6639BA, 0x1F2328],
             dark: [0x0D1117, 0xF0F6FC, 0xFF7B72, 0xFFA657, 0x79C0FF, 0x9198A1, 0xD2A8FF, 0xF0F6FC]),
        // "Gruvbox Light" and "Gruvbox Dark", Zed's built-in (zed at a83ce67, assets/themes).
        Self("Gruvbox", light: [0xFBF1C7, 0x282828, 0x9D0006, 0xB57613, 0x8F3E71, 0x7C6F64, 0x79740E, 0x665C54],
             dark: [0x282828, 0xEBDBB2, 0xFB4833, 0xFABD2E, 0xD3869B, 0xA89984, 0xB8BB25, 0xA89984]),
        // Dayfox and Nightfox, Zed's nightfox 0.10.6 (github.com/cange/nightfox.zed), opaque.
        Self("Nightfox", light: [0xF6F2EE, 0x3D2B5A, 0x6E33CE, 0xAC5402, 0x955F61, 0x837A72, 0x223D90, 0x643F61],
             dark: [0x192330, 0xCDCECF, 0x9D79D6, 0xDBC074, 0xF4A261, 0x738091, 0x86ABDC, 0xAEAFB0]),
        // "One Light" and "One Dark", Zed's built-in (zed at a83ce67, assets/themes).
        Self("One", light: [0xFAFAFA, 0x242529, 0xA449AB, 0x3882B7, 0xAD6E25, 0xA2A3A7, 0x5B79E3, 0x4D4F52],
             dark: [0x282C33, 0xACB2BE, 0xB477CF, 0x6EB4BF, 0xBF956A, 0x5D636F, 0x73ADE9, 0xB2B9C6]),
        // Ethan Schoonover's palette (github.com/altercation/solarized), its vim colours' roles:
        // Statement green, Type yellow, Constant cyan, Comment base1/base01, Identifier blue, text.
        Self("Solarized", light: [0xFDF6E3, 0x657B83, 0x859900, 0xB58900, 0x2AA198, 0x93A1A1, 0x268BD2, 0x657B83],
             dark: [0x002B36, 0x839496, 0x859900, 0xB58900, 0x2AA198, 0x586E75, 0x268BD2, 0x839496]),
    ]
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
    /// A card: the system text background (or `fill`), edged in the separator colour.
    func cardBackground(radius: Double, fill: Color = Theme.card) -> some View {
        modifier(Card(radius: radius, fill: fill))
    }
}

/// The edge is one device pixel: half a point on Retina, a point at 1x, where half a point
/// smears over two pixels and the card fades into a white window behind the glass.
private struct Card: ViewModifier {
    let radius: Double
    let fill: Color
    @Environment(\.displayScale) private var scale

    func body(content: Content) -> some View {
        content
            .background(fill, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.border, lineWidth: 1 / max(1, scale)))
    }
}
