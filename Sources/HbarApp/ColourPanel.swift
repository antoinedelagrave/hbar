import AppKit
import HbarCore

/// The system colour panel, driven by hand: SwiftUI's ColorPicker draws a native well, and
/// the well also reset the panel's level, leaving it under ours.
@MainActor
final class ColourPanel: NSObject {
    static let shared = ColourPanel()
    private var pick: (RGB) -> Void = { _ in }

    func show(_ colour: RGB, pick: @escaping (RGB) -> Void) {
        let panel = NSColorPanel.shared
        panel.setTarget(nil) // setting the colour below must not call the previous target
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.color = NSColor(srgbRed: colour.red, green: colour.green, blue: colour.blue, alpha: 1)
        self.pick = pick
        panel.setTarget(self)
        panel.setAction(#selector(changed))
        panel.level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1) // above Hbar's panel
        panel.orderFront(nil)
    }

    @objc private func changed(_ panel: NSColorPanel) {
        // wide-gamut picks convert slightly outside 0...1, which render refuses
        guard let c = panel.color.usingColorSpace(.sRGB) else { return }
        let unit = { (v: CGFloat) in min(max(Double(v), 0), 1) }
        pick(RGB(red: unit(c.redComponent), green: unit(c.greenComponent), blue: unit(c.blueComponent)))
    }
}
