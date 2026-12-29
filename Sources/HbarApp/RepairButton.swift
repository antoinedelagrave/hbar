import SwiftUI

/// What the error box offers when no rule's Fix applies, under the reason: a text button that
/// names what will run (HIG generative-ai.md:16), Apple Intelligence's symbol only when the
/// model is asked. While it works it says so (generative-ai.md:38-39), from 150 ms on: a rule
/// answers at once and the model in 0.25-0.7 s, and a shorter flash would flicker; the symbol's
/// two subcircles swing through each other (SwingingLogo). Under Reduce Motion it stays still.
struct RepairLink: View {
    let working: Bool
    /// The model is asked (a TeX error); else a rule (the references removed).
    let model: Bool
    let action: () -> Void
    @ViewState private var showsWork = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String {
        model ? (showsWork ? "Repairing with Apple Intelligence…" : "Repair with Apple Intelligence")
            : (showsWork ? "Removing the references…" : "Remove the references")
    }

    var body: some View {
        Button(action: action) {
            if model {
                Label { Text(title) } icon: { SwingingLogo(running: showsWork && !reduceMotion) }
            } else {
                Text(title)
            }
        }
        .buttonStyle(.link)
        .disabled(working)
        .task(id: working) {
            guard working else { showsWork = false; return }
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled { showsWork = true }
        }
        .help(model ? "Rules first, then Apple Intelligence on this Mac. You check the result." : "Each unresolved reference prints ?? on its own: remove them.")
    }
}

/// Apple Intelligence's symbol; running, its two subcircles swing through each other (logo,
/// circle, logo, every 1.2 s), drawn as `Subcircles` in the symbol's own frame.
private struct SwingingLogo: View {
    let running: Bool
    /// The symbol's side next to the link's text.
    static let side = 13.0

    var body: some View {
        let symbol = Image(systemName: "apple.intelligence").resizable().scaledToFit()
        Group {
            if running {
                TimelineView(.animation) { context in
                    let t = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
                    Subcircles(amplitude: cos(2 * .pi * t))
                        .stroke(style: StrokeStyle(lineWidth: Subcircles.line * Self.side, lineCap: .round, lineJoin: .round))
                }
            } else {
                symbol
            }
        }
        .frame(width: Self.side, height: Self.side)
    }
}

/// The Apple Intelligence logo as its two wavy subcircles, r = R ± a cos(3.5 theta) about the
/// centre: one closed curve going round twice. Fitted to the symbol drawn in a square: its ink
/// box within 1 pt at 64 pt, three quarters of their ink shared. `amplitude` scales the waves:
/// 1 the logo, 0 a circle, -1 the logo again (the subcircles swapped).
struct Subcircles: Shape {
    var amplitude: Double
    /// Over the half side: the mean radius and the waves' size; the stroke, over the side.
    static let radius = 0.72, wave = 0.176, line = 0.0715

    func path(in rect: CGRect) -> Path {
        let h = min(rect.width, rect.height) / 2, c = CGPoint(x: rect.midX, y: rect.midY)
        let (r0, a) = (Self.radius * h, Self.wave * h * amplitude)
        var path = Path()
        let steps = 480
        for i in 0...steps {
            // twice round: the second pass is the other subcircle (the cosine changes sign)
            let theta = 4 * Double.pi * Double(i) / Double(steps)
            let r = r0 + a * cos(3.5 * theta)
            let p = CGPoint(x: c.x + r * sin(theta), y: c.y - r * cos(theta))
            i == 0 ? path.move(to: p) : path.addLine(to: p)
        }
        path.closeSubpath()
        return path
    }
}
