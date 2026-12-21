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
    /// The frame's width for a height: the ink box, rings and strokes included (the nodes are
    /// 1.157 times wider apart than tall, as printed).
    static func width(height: Double) -> Double { height * 2 * ((0.5 - inset) * 1.157 + inset) }
    /// Node centre to the ink's edge, over the height: ring radius 0.075 plus half the 0.045 stroke.
    private static let inset = 0.075 + 0.045 / 2

    func path(in rect: CGRect) -> Path {
        let (cx, cy) = (rect.midX, rect.midY)
        let side = min(rect.width, rect.height)
        let r = side * 0.075, line = side * 0.045
        // the ink fills the rect, no more: an image of the frame (the settings toolbar) cut the
        // outer rings when the nodes sat at 0.42 of the height
        let ry = rect.height / 2 - side * Self.inset, rx = ry * 1.157, sy = ry * 0.49
        let top = CGPoint(x: cx, y: cy - ry), bottom = CGPoint(x: cx, y: cy + ry), centre = CGPoint(x: cx, y: cy)
        let ul = CGPoint(x: cx - rx, y: cy - sy), ur = CGPoint(x: cx + rx, y: cy - sy)
        let ll = CGPoint(x: cx - rx, y: cy + sy), lr = CGPoint(x: cx + rx, y: cy + sy)
        let edges = [(centre, ul), (centre, ur), (centre, ll), (centre, lr),
                     (top, ll), (top, lr), (bottom, ul), (bottom, ur),
                     (top, ul), (top, ur), (bottom, ll), (bottom, lr)]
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

/// The repair button: the glyph and "Repair" in a capsule outlined in the glyph's colours, so
/// the AI action is identifiable (HIG generative-ai.md:16) and reads as a button with a verb
/// (buttons.md:27). Pointing at it brings up a soft glow in the same colours. While it works a
/// light runs round the outline and the label says so (generative-ai.md:38-39), from 150 ms
/// on: a rule answers at once and the model in 0.25-0.7 s, and a shorter flash would flicker.
/// When the repair lands, the same capsule becomes Accept: it drops the glyph and narrows,
/// so the choice reads as the result of the click. Under Reduce Motion nothing runs or moves.
struct RepairButton: View {
    enum Phase { case offer, working, accept }
    let phase: Phase
    let action: () -> Void
    @ViewState private var hovering = false
    @ViewState private var showsWork = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private var title: String { phase == .accept ? "Accept" : showsWork ? "Repairing…" : "Repair" }
    private var running: Bool { showsWork && !reduceMotion }

    var body: some View {
        // the capsule is drawn here, in the one view that lives through all three phases
        Button(action: action) {
            HStack(spacing: 5) {
                if phase != .accept {
                    FMGlyph().fill(FMGlyph.gradient)
                        .frame(width: FMGlyph.width(height: 12), height: 12)
                        .transition(.opacity.animation(.easeIn(duration: 0.1)))
                }
                // the word swaps at once (no cross-fade) and moves with the capsule's edge, in a
                // frame clipped as it reshapes: a longer word is revealed from its start
                ZStack(alignment: .leading) {
                    Text(title).fixedSize().contentTransition(.identity)
                }
                .clipped()
            }
            // the panel's chip padding: as tall as Revert beside it
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .foregroundStyle(Theme.text)
            .background(Theme.card)
            // the glyph fading out as the capsule narrows stays inside it
            .clipShape(Capsule())
            .overlay { outline }
            .contentShape(Capsule())
        }
        .buttonStyle(Pressable())
        .background { glow }
        .disabled(phase == .working)
        .onHover { hovering = $0 }
        // not withAnimation: the panel's outermost `.transaction` drops animations from above;
        // an `.animation(_:value:)` this deep wins over it
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.35), value: hovering)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : Motion.toggle, value: showsWork)
        .task(id: phase) {
            guard phase == .working else { showsWork = false; return }
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { showsWork = true }
        }
        .accessibilityLabel(phase == .working ? "Repairing" : title)
        .help(phase == .accept ? "Keep the repair. Check it first: a repair that compiles can still be wrong."
              : "Repair the source: rules first, then Apple Intelligence on this Mac. You check the result.")
    }

    /// The gradient outline; running, a light goes round it once per 1.2 s over a faint copy.
    /// Both layers always there, faded in and out, so the outline stays one shape.
    private var outline: some View {
        ZStack {
            Capsule().strokeBorder(FMGlyph.gradient.opacity(running ? 0.25 : 1), lineWidth: 1)
            TimelineView(.animation(paused: !running)) { context in
                let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
                Capsule().strokeBorder(AngularGradient(stops: Self.light, center: .center, angle: .degrees(turn * 360)), lineWidth: 1)
            }
            .opacity(running ? 1 : 0)
        }
    }

    /// A comet: clear, then the glyph's top colour brightening into its bottom one.
    private static let light: [Gradient.Stop] = {
        let top = Color(.sRGB, red: 0x9B / 255.0, green: 0xEB / 255.0, blue: 0x66 / 255.0)
        let bottom = Color(.sRGB, red: 0x22 / 255.0, green: 0x96 / 255.0, blue: 0xD8 / 255.0)
        return [.init(color: top.opacity(0), location: 0), .init(color: top.opacity(0), location: 0.4),
                .init(color: top, location: 0.85), .init(color: bottom, location: 0.99), .init(color: bottom.opacity(0), location: 1)]
    }()

    /// Blurred copy of the capsule, fading in under the pointer (not while working: the
    /// running light says enough).
    private var glow: some View {
        Capsule()
            .fill(FMGlyph.gradient)
            .padding(-2)
            .blur(radius: 5)
            .opacity(hovering && phase != .working ? (scheme == .dark ? 0.5 : 0.4) : 0)
            .scaleEffect(reduceMotion ? 1 : (hovering && phase != .working ? 1 : 0.9))
    }

    /// Dims while pressed, like the panel's chips.
    private struct Pressable: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
        }
    }
}
