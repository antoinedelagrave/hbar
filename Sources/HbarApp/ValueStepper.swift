import AppKit
import SwiftUI

/// − value +, in one capsule: the value is typed (Return or leaving the field applies it),
/// clicked by a step, or by ten steps with Shift (HIG Steppers: a stepper next to a field
/// when values range widely; Shift-click for larger changes). ↑↓ in the field step too.
struct ValueStepper: View {
    /// What the value is, for VoiceOver ("Font size").
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 1.0
    let unit: String

    var body: some View {
        HStack(spacing: 0) {
            button("Decrease \(label)", "minus", by: -1)
            HStack(spacing: 2) {
                TextField(label, value: clamped, format: .number)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 28)
                    .onKeyPress(.upArrow) { nudge(1); return .handled }
                    .onKeyPress(.downArrow) { nudge(-1); return .handled }
                Text(unit).foregroundStyle(Theme.textMuted)
            }
            button("Increase \(label)", "plus", by: 1)
        }
        .padding(.vertical, 1)
        .cardBackground(radius: 5) // as the chips (Chip); 26 pt tall, as the mode chips' group
    }

    /// Typed values are whole numbers within range: anything else is brought back into it.
    private var clamped: Binding<Double> {
        Binding(get: { value }, set: { typed in
            guard typed.isFinite else { return }
            value = min(max(typed.rounded(), range.lowerBound), range.upperBound)
        })
    }

    private func nudge(_ direction: Double) {
        let steps = NSEvent.modifierFlags.contains(.shift) ? 10.0 : 1.0
        clamped.wrappedValue = value + direction * steps * step
    }

    private func button(_ title: String, _ symbol: String, by direction: Double) -> some View {
        let enabled = direction < 0 ? value > range.lowerBound : value < range.upperBound
        return Button { nudge(direction) } label: {
            // the whole 26 x 24 pt is the click target, not just the glyph
            Image(systemName: symbol).imageScale(.small).frame(width: 26, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // label colour: in the secondary grey, next to the number, they read as disabled
        .foregroundStyle(enabled ? Theme.text : Theme.textDim)
        .accessibilityLabel(title)
        .disabled(!enabled)
    }
}
