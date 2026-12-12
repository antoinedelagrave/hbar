import Carbon.HIToolbox

/// A system-wide shortcut via Carbon's RegisterEventHotKey: public API, no Accessibility
/// permission, and the key press is consumed rather than also reaching the front app.
// one hotkey at a time; dispatch on EventHotKeyID.id if a second one is needed
@MainActor
final class HotKey {
    private static var action: (() -> Void)?
    /// One handler for the app's lifetime: one per registration would run the action once per handler.
    private static var handlerInstalled = false
    private var ref: EventHotKeyRef?

    /// nil when Carbon refuses it. A clash with another app goes undetected: both register
    /// and only one gets the press; eventHotKeyExistsErr is same-process only.
    init?(_ shortcut: Shortcut, action: @escaping () -> Void) {
        if !Self.handlerInstalled {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            // Carbon delivers on the main thread's event loop
            let handler: EventHandlerUPP = { _, _, _ in
                MainActor.assumeIsolated { HotKey.action?() }
                return noErr
            }
            guard InstallEventHandler(GetApplicationEventTarget(), handler, 1, &spec, nil, nil) == noErr else { return nil }
            Self.handlerInstalled = true
        }
        guard RegisterEventHotKey(UInt32(shortcut.keyCode), UInt32(shortcut.modifiers), EventHotKeyID(signature: 0x4C54_5874, id: 1), // 'LTXt'
                                  GetApplicationEventTarget(), 0, &ref) == noErr
        else { return nil }
        Self.action = action
    }

    /// Lets the keys go: before registering a new shortcut, or while one is recorded.
    func unregister() {
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
    }
}
