import AppKit
import SwiftUI

/// − value +, in one capsule: the value is typed (Return or leaving the field applies it,
/// Esc puts the old one back), clicked by a step, or by ten steps with Shift (HIG Steppers: a
/// stepper next to a field when values range widely; Shift-click for larger changes). ↑↓ in
/// the field step too.
struct ValueStepper: View {
    /// What the value is, for VoiceOver ("Font size").
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step = 1.0
    let unit: String

    /// The field's text, applied only on commit: a value bound to the field took every
    /// keystroke ("12" went through 6, the first digit clamped), and each pause re-rendered.
    @ViewState private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 0) {
            button("Decrease \(label)", "minus", by: -1)
            HStack(spacing: 2) {
                TextField(label, text: $text)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 28)
                    .focused($focused)
                    .onSubmit(commit)
                    .onChange(of: focused) { if !focused { commit() } }
                    // shows changes from elsewhere: the buttons, the arrows, Reset All
                    .onChange(of: value, initial: true) { text = Self.format(value) }
                    .onKeyPress(.upArrow) { nudge(1); return .handled }
                    .onKeyPress(.downArrow) { nudge(-1); return .handled }
                    .onKeyPress(.escape) { text = Self.format(value); focused = false; return .handled }
                Text(unit).foregroundStyle(Theme.textMuted)
            }
            button("Increase \(label)", "plus", by: 1)
        }
        .padding(.vertical, 1)
        .cardBackground(radius: 5) // as the chips (Chip); 26 pt tall, as the mode chips' group
    }

    private static func format(_ v: Double) -> String { v.formatted(.number) }

    /// The typed number, or nil when the text is not one.
    private var typed: Double? {
        (try? Double(text.trimmingCharacters(in: .whitespaces), format: .number)).flatMap { $0.isFinite ? $0 : nil }
    }

    /// Typed values are whole numbers within range: anything else is brought back into it, and
    /// text that is no number gives the old value back.
    private func set(_ v: Double) {
        value = min(max(v.rounded(), range.lowerBound), range.upperBound)
        text = Self.format(value) // also when clamping left the value as it was
    }

    private func commit() {
        if let typed { set(typed) } else { text = Self.format(value) }
    }

    /// From the typed number when there is one, so 50 then ↑ or + gives 50 + a step (out of
    /// editing the text is the value).
    private func nudge(_ direction: Double) {
        let steps = NSEvent.modifierFlags.contains(.shift) ? 10.0 : 1.0
        set((typed ?? value) + direction * steps * step)
    }

    private func button(_ title: String, _ symbol: String, by direction: Double) -> some View {
        let enabled = direction < 0 ? value > range.lowerBound : value < range.upperBound
        return Button { nudge(direction) } label: {
            // the whole 26 x 24 pt is the click target, not just the glyph
            Image(systemName: symbol).imageScale(.small).frame(width: 26, height: 24).hoverFill(radius: 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // label colour: in the secondary grey, next to the number, they read as disabled
        .foregroundStyle(enabled ? Theme.text : Theme.textDim)
        .accessibilityLabel(title)
        .disabled(!enabled)
    }
}
