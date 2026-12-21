import SwiftUI

/// The repair glyph, drawn after the logo the `fm` command prints (macOS 27, `fm --help`): seven
/// ring nodes, a pointy-top hexagon and its centre, joined by four spokes, four long diagonals
/// and four outer edges. Proportions as printed: 1.16 times wider than a regular hexagon.
struct FMGlyph: Shape {
    /// The colours of Apple's Foundation Models artwork, top to bottom.
    static let gradient = LinearGradient(
        colors: [Color(.sRGB, red: 0x9B / 255.0, green: 0xEB / 255.0, blue: 0x66 / 255.0),
                 Color(.sRGB, red: 0x22 / 255.0, green: 0x96 / 255.0, blue: 0xD8 / 255.0)],
        startPoint: .top, endPoint: .bottom)
    static func width(height: Double) -> Double { height * 1.157 }

    func path(in rect: CGRect) -> Path {
        let (cx, cy) = (rect.midX, rect.midY)
        let ry = rect.height * 0.42, rx = ry * 1.157, sy = ry * 0.49
        let top = CGPoint(x: cx, y: cy - ry), bottom = CGPoint(x: cx, y: cy + ry), centre = CGPoint(x: cx, y: cy)
        let ul = CGPoint(x: cx - rx, y: cy - sy), ur = CGPoint(x: cx + rx, y: cy - sy)
        let ll = CGPoint(x: cx - rx, y: cy + sy), lr = CGPoint(x: cx + rx, y: cy + sy)
        let edges = [(centre, ul), (centre, ur), (centre, ll), (centre, lr),
                     (top, ll), (top, lr), (bottom, ul), (bottom, ur),
                     (top, ul), (top, ur), (bottom, ll), (bottom, lr)]
        let side = min(rect.width, rect.height)
        let r = side * 0.075, line = side * 0.045
        var lines = Path()
        for (a, b) in edges { // stop at the rings, which stay open
            let d = hypot(b.x - a.x, b.y - a.y), (ux, uy) = ((b.x - a.x) / d, (b.y - a.y) / d)
            lines.move(to: CGPoint(x: a.x + ux * r, y: a.y + uy * r))
            lines.addLine(to: CGPoint(x: b.x - ux * r, y: b.y - uy * r))
        }
        // one outline: filling overlapping pieces separately leaves holes (even-odd)
        var glyph = lines.strokedPath(StrokeStyle(lineWidth: line, lineCap: .round))
        for n in [top, bottom, centre, ul, ur, ll, lr] {
            let ring = Path(ellipseIn: CGRect(x: n.x - r, y: n.y - r, width: 2 * r, height: 2 * r))
            glyph = glyph.union(ring.strokedPath(StrokeStyle(lineWidth: line)))
        }
        return glyph
    }
}

/// The repair button: the glyph alone on a card in the glyph's colours, so the AI feature is
/// identifiable (HIG generative-ai.md:16) with colour on the one primary action (color.md:39),
/// and "Repair" under it like a toolbar item's label. Pointing at it brings up a soft glow in
/// the same colours; while it works the glow breathes and the label says so
/// (generative-ai.md:38-39). Under Reduce Motion the glow fades in and out without moving.
struct RepairButton: View {
    let working: Bool
    let action: () -> Void
    @ViewState private var hovering = false
    @ViewState private var breathing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private var lit: Bool { hovering || working }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                FMGlyph().fill(FMGlyph.gradient)
                    .frame(width: FMGlyph.width(height: 16), height: 16)
                    .frame(width: 32, height: 24)
                    .background {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Theme.card)
                            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(FMGlyph.gradient, lineWidth: 1))
                    }
                    .background { glow }
                Text(working ? "Repairing…" : "Repair")
                    .font(Theme.note)
                    .foregroundStyle(Theme.textMuted)
                    .fixedSize()
            }
            .frame(minWidth: 64) // "Repairing…" is wider: the pane does not shift
            .contentShape(Rectangle())
        }
        .buttonStyle(Pressable())
        .disabled(working)
        .onHover { hovering = $0 }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.35), value: lit)
        // not withAnimation: the panel's outermost `.transaction` drops animations from above;
        // an `.animation(_:value:)` this deep wins over it
        .onChange(of: working, initial: true) { _, now in breathing = now && !reduceMotion }
        .accessibilityLabel(working ? "Repairing" : "Repair")
        .help("Repair the source: rules first, then Apple Intelligence on this Mac. You check the result.")
    }

    /// Blurred copy of the card, larger and fading in when lit.
    private var glow: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(FMGlyph.gradient)
            .padding(-3)
            .blur(radius: 6)
            .opacity(lit ? (breathing ? 0.35 : (scheme == .dark ? 0.6 : 0.5)) : 0)
            .scaleEffect(reduceMotion ? 1 : (lit ? 1 : 0.85))
            .animation(breathing ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : .smooth(duration: 0.35), value: breathing)
    }

    /// Dims while pressed, like the panel's other buttons (Chip).
    private struct Pressable: ButtonStyle {
        @Environment(\.isEnabled) private var enabled
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.opacity(configuration.isPressed ? 0.7 : (enabled ? 1 : 0.85))
        }
    }
}
