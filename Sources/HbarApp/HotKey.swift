import Carbon.HIToolbox

/// A system-wide shortcut via Carbon's RegisterEventHotKey: public API, no Accessibility
/// permission, and the key press is consumed rather than also reaching the front app.
// one hotkey only; dispatch on EventHotKeyID.id if a second one is needed
@MainActor
final class HotKey {
    private static var action: (() -> Void)?
    private var ref: EventHotKeyRef?

    /// nil when Carbon refuses it. A clash with another app goes undetected: both register
    /// and only one gets the press; eventHotKeyExistsErr is same-process only.
    init?(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // Carbon delivers on the main thread's event loop
        let handler: EventHandlerUPP = { _, _, _ in
            MainActor.assumeIsolated { HotKey.action?() }
            return noErr
        }
        guard InstallEventHandler(GetApplicationEventTarget(), handler, 1, &spec, nil, nil) == noErr,
              RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: 0x4C54_5874, id: 1), // 'LTXt'
                                  GetApplicationEventTarget(), 0, &ref) == noErr
        else { return nil }
        Self.action = action
    }
}
