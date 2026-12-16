import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The global shortcut that opens the panel: Carbon key code and modifiers, and the key's
/// name as it was typed (shown in the settings).
// the name is from the layout at recording time; translate keyCode with UCKeyTranslate if layouts change under it
struct Shortcut: Codable, Equatable {
    var keyCode: Int
    /// Carbon flags: cmdKey, optionKey, controlKey, shiftKey.
    var modifiers: Int
    var key: String

    static let standard = Shortcut(keyCode: kVK_ANSI_L, modifiers: controlKey | optionKey | cmdKey, key: "L")

    var label: String {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
            .filter { modifiers & $0.0 != 0 }.map(\.1).joined() + key
    }

    init(keyCode: Int, modifiers: Int, key: String) {
        (self.keyCode, self.modifiers, self.key) = (keyCode, modifiers, key)
    }

    /// The shortcut a key press makes, or nil without ⌘, ⌃ or ⌥: on a bare key (or ⇧ alone) it
    /// would take that key away from every app.
    init?(event: NSEvent) {
        let flags = event.modifierFlags
        let modifiers = [(NSEvent.ModifierFlags.command, cmdKey), (.option, optionKey), (.control, controlKey), (.shift, shiftKey)]
            .filter { flags.contains($0.0) }.reduce(0) { $0 | $1.1 }
        guard modifiers & (cmdKey | optionKey | controlKey) != 0 else { return nil }
        let typed = (event.characters(byApplyingModifiers: []) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let code = Int(event.keyCode)
        self.init(keyCode: code, modifiers: modifiers, key: Self.names[code] ?? (typed.isEmpty ? "key \(code)" : typed))
    }

    /// Keys whose character is invisible or private-use.
    private static let names: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]
}

/// The shortcut as a button: click, press the new keys; Esc cancels. Keys pressed meanwhile go
/// nowhere else (⌘, or Esc would act on the settings).
struct ShortcutRecorder: View {
    let shortcut: Shortcut
    @Binding var recording: Bool
    let record: (Shortcut) -> Void
    @ViewState private var monitor: Any?

    var body: some View {
        Button(recording ? "Press the keys, Esc cancels" : shortcut.label) { recording.toggle() }
            .buttonStyle(Chip(selected: true))
            .onChange(of: recording) { if recording { listen() } else { stopListening() } }
            .onDisappear { recording = false; stopListening() }
    }

    private func listen() {
        let (record, recording) = (record, $recording)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if Int(event.keyCode) == kVK_Escape {
                recording.wrappedValue = false
            } else if let shortcut = Shortcut(event: event) {
                record(shortcut)
                recording.wrappedValue = false
            }
            return nil
        }
    }

    private func stopListening() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
