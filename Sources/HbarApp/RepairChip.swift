import SwiftUI

/// What the error box offers when no rule's Fix applies, under the reason: a chip like Accept
/// and Revert, naming what will run (HIG generative-ai.md:16), Apple Intelligence's symbol only
/// when the model is asked. While it works the title stays (the box keeps its size) and the symbol's two
/// subcircles swing through each other (SwingingLogo), from 150 ms on: a rule answers at once
/// and the model in 0.25-0.7 s, and a shorter flash would flicker. VoiceOver hears that it
/// works (generative-ai.md:38-39). Under Reduce Motion the symbol stays still.
struct RepairChip: View {
    let working: Bool
    /// The model is asked (a TeX error); else a rule (the references removed).
    let model: Bool
    let action: () -> Void
    @ViewState private var showsWork = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var title: String { model ? "Repair with Apple Intelligence" : "Remove the references" }

    var body: some View {
        Button(action: action) {
            if model {
                Label { Text(title) } icon: { SwingingLogo(running: showsWork && !reduceMotion) }
            } else {
                Text(title)
            }
        }
        .buttonStyle(Chip(selected: true)) // a chip: link styling read as the reason's text (color.md:10)
        .font(Theme.ui) // Accept's and Revert's size, not the reason's
        .disabled(working)
        .accessibilityLabel(showsWork ? (model ? "Repairing with Apple Intelligence" : "Removing the references") : title)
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
struct SwingingLogo: View {
    let running: Bool
    /// The symbol's side next to the chip's text.
    static let side = 13.0

    var body: some View {
        Group {
            if running {
                Swing()
            } else {
                Image(systemName: "apple.intelligence").resizable().scaledToFit()
            }
        }
        .frame(width: Self.side, height: Self.side)
    }

    /// Timed from its own start (a new view each time the work starts), so the swing leaves
    /// the still symbol from the logo, not from wherever the clock was.
    private struct Swing: View {
        @ViewState private var start = Date()
        var body: some View {
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSince(start) / 1.2
                Subcircles(amplitude: cos(2 * .pi * t))
                    .stroke(style: StrokeStyle(lineWidth: Subcircles.line * SwingingLogo.side, lineCap: .round, lineJoin: .round))
            }
        }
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
