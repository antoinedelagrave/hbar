import SwiftUI

/// A grip on a box's bottom edge: drag to change the box's height. The panel's top edge is
/// fixed, so it grows downward, never past the bottom of the screen.
struct ResizeGrip: View {
    @Binding var height: Double
    var minimum = 60.0

    @ViewState private var start: Double?
    @ViewState private var room = 0.0
    @ViewState private var hovering = false

    var body: some View {
        Capsule()
            .fill(Theme.textDim.opacity(hovering || start != nil ? 0.9 : 0.45))
            .frame(width: 36, height: 4)
            .frame(maxWidth: .infinity, minHeight: 12)
            .contentShape(Rectangle())
            .offset(y: 6) // half in the box, half in the gap below it
            .onHover { inside in
                hovering = inside
                if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
            }
            // a grip removed under the pointer (⌘, swaps in the settings) may get no exit event
            .onDisappear { if hovering { NSCursor.pop(); hovering = false } }
            // global = window coordinates; the window's top does not move, so they stay put while
            // the panel grows under the pointer (local ones would move with the grip and jitter)
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { drag in
                    if start == nil {
                        start = height
                        room = Self.roomBelowPanel()
                    }
                    height = min(max(start! + drag.translation.height, minimum), start! + room)
                }
                .onEnded { _ in start = nil })
            .help("Drag to resize")
    }

    /// How far the panel can grow before its bottom reaches the screen's bottom.
    private static func roomBelowPanel() -> Double {
        guard let panel = NSApp.windows.first(where: { $0 is Panel }), let screen = panel.screen ?? NSScreen.main
        else { return 200 }
        return max(panel.frame.minY - screen.visibleFrame.minY - 8, 0)
    }
}
