import AppKit
import HbarCore
import SwiftUI

/// A plain NSTextView rather than SwiftUI's TextEditor: TextEditor cannot colour text on
/// macOS 14, and it turns on smart quotes and dashes, which corrupt LaTeX (`` and --).
struct CodeEditor: NSViewRepresentable {
    @Binding var text: String
    /// Names the text view, so the panel can find the source editor whatever is above it.
    var identifier: NSUserInterfaceItemIdentifier?
    /// A span to flash once (a repair's writing); a new mark flashes again.
    var mark: EditorMark?
    /// A span underlined while the text is still the one it was found in (where TeX stopped).
    var tint: EditorSpan?
    /// The squiggle flows: a repair of it is running.
    var flowing = false
    /// The error box is open: the token stays lit, as it is while the pointer is on it.
    var lit = false
    /// How far above the token's bottom the squiggle's centre line runs.
    static let squiggleCentre = 1.5
    /// A click on the underlined token, with its rectangle on screen (the error box opens at it).
    var onTintClick: ((NSRect) -> Void)?
    /// The pointer onto the underlined token (its rectangle on screen) or off it (nil).
    var onTintHover: ((NSRect?) -> Void)?
    /// Whether the underlined token is in the visible part (true with none), at each placing and
    /// scroll: out of view, the panel shows its indicator instead.
    var onTintVisible: ((Bool) -> Void)?
    /// The source scrolled (the error box closes, as a popover does).
    var onScroll: (() -> Void)?
    /// A new value: scroll the underlined token into view and open the box at it (onTintClick).
    var reveal = 0
    /// The person edited the text (not a replacement from the binding).
    var onEdit: (() -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        let tv = scroll.documentView as! NSTextView
        tv.identifier = identifier
        tv.isRichText = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.drawsBackground = false
        tv.font = Theme.code
        tv.textContainerInset = NSSize(width: 2, height: 6)
        tv.delegate = context.coordinator
        tv.textStorage?.delegate = context.coordinator
        tv.string = text
        context.coordinator.watchClicks(on: tv)
        context.coordinator.watchScrolls(of: scroll)
        context.coordinator.revealed = reveal
        return scroll
    }

    static func dismantleNSView(_: NSScrollView, coordinator: Coordinator) { coordinator.stopWatching() }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let tv = scroll.documentView as! NSTextView
        (context.coordinator.text, context.coordinator.onTintClick, context.coordinator.onEdit) = ($text, onTintClick, onEdit)
        (context.coordinator.onTintHover, context.coordinator.onTintVisible, context.coordinator.onScroll) = (onTintHover, onTintVisible, onScroll)
        // a repair landing over the squiggle: where it stood, before the new text removes it
        let old = tv.string
        let settling = mark.map { $0.id != context.coordinator.flashed } == true ? context.coordinator.squiggle() : nil
        replaceText(in: tv)
        // after the text it lies in
        if let mark, mark.id != context.coordinator.flashed {
            context.coordinator.flash(mark, in: tv)
            if let settling { context.coordinator.settle(settling, from: old, in: tv) }
        }
        context.coordinator.tint(tint?.text == tv.string ? tint?.range : nil, flowing: flowing, in: tv)
        context.coordinator.light(box: lit)
        if reveal != context.coordinator.revealed {
            context.coordinator.revealed = reveal
            context.coordinator.reveal(in: tv)
        }
    }

    private func replaceText(in tv: NSTextView) {
        // e.g. an equation reopened from the clipboard. Not `tv.string = text`: that leaves the
        // typing undo stack on the old text, and ⌘Z then raised NSRangeException; this way ⌘Z
        // brings the old text back
        guard tv.string != text else { return }
        let all = NSRange(location: 0, length: (tv.string as NSString).length)
        tv.breakUndoCoalescing()
        guard tv.shouldChangeText(in: all, replacementString: text) else { return }
        tv.textStorage?.replaceCharacters(in: all, with: text)
        tv.didChangeText()
    }

    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        /// Refreshed at every update: the one from makeCoordinator read the text of the first
        /// render ("") during later updates, so a replacement looked like an edit.
        var text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        /// The last mark flashed, and its fade while it runs.
        var flashed: UUID?
        private var fade: Task<Void, Never>?
        /// The span tinted now, and its mark behind the text.
        private var tinted: NSTextRange?
        private var tintMark: SpanMark?
        /// Where the underline last stood: back at the same place, it shows without sliding.
        private var lastPlace: NSRange?
        var onTintClick: ((NSRect) -> Void)?
        var onTintHover: ((NSRect?) -> Void)?
        var onEdit: (() -> Void)?
        private var clicks: Any?
        /// Over the underlined token: entered and exited come only from pointer moves, so text
        /// placed under a resting pointer (typing hides it) opens nothing.
        private var hoverArea: NSTrackingArea?
        private weak var hoverView: NSTextView?
        /// Either lights the token: the pointer on it, its box open.
        private var pointerOn = false, boxOpen = false

        @MainActor func light(box open: Bool) { boxOpen = open; relight() }
        @MainActor private func relight() { tintMark?.lit(pointerOn || boxOpen) }

        @MainActor private func track(_ rect: CGRect?, in tv: NSTextView) {
            if let hoverArea { tv.removeTrackingArea(hoverArea) }
            hoverArea = nil
            pointerOn = false
            onTintHover?(nil)
            guard let rect, !rect.isNull else { return }
            hoverView = tv
            let area = NSTrackingArea(rect: rect, options: [.mouseEnteredAndExited, .activeAlways], owner: self)
            tv.addTrackingArea(area)
            hoverArea = area
        }

        @MainActor @objc func mouseEntered(with _: NSEvent) {
            guard let tv = hoverView, let rect = tintOnScreen(in: tv) else { return }
            pointerOn = true
            relight()
            onTintHover?(rect)
        }

        @MainActor @objc func mouseExited(with _: NSEvent) {
            pointerOn = false
            relight()
            onTintHover?(nil)
        }

        /// Clicks on the underlined token, seen before the text view places the caret (it still does).
        @MainActor func watchClicks(on tv: NSTextView) {
            clicks = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self, weak tv] event in
                MainActor.assumeIsolated {
                    guard let self, let tv, event.window === tv.window,
                          let mark = self.tintMark, !mark.isHidden,
                          mark.hitRect.contains(tv.convert(event.locationInWindow, from: nil)),
                          let rect = self.tintOnScreen(in: tv) else { return }
                    self.onTintClick?(rect)
                }
                return event
            }
        }

        /// The underlined token's rectangle on screen, nil when nothing is underlined.
        @MainActor private func tintOnScreen(in tv: NSTextView) -> NSRect? {
            guard let mark = tintMark, !mark.isHidden, !mark.hitRect.isNull, let window = tv.window else { return nil }
            return window.convertToScreen(tv.convert(mark.hitRect, to: nil))
        }

        @MainActor func stopWatching() {
            if let clicks { NSEvent.removeMonitor(clicks) }
            clicks = nil
            NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: nil)
        }

        var onTintVisible: ((Bool) -> Void)?
        var onScroll: (() -> Void)?
        var revealed = 0
        private var scrolledTo: NSPoint?

        /// Scrolls of the source (the clip view's origin moving, not its size: resizing the editor
        /// is no scroll). Reported a turn later: a scroll can happen inside a SwiftUI update
        /// (replacing the text), where the model must not change.
        @MainActor func watchScrolls(of scroll: NSScrollView) {
            scroll.contentView.postsBoundsChangedNotifications = true
            scrolledTo = scroll.contentView.bounds.origin
            NotificationCenter.default.addObserver(self, selector: #selector(clipMoved(_:)), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        }

        @MainActor @objc private func clipMoved(_ note: Notification) {
            guard let clip = note.object as? NSClipView, let tv = clip.documentView as? NSTextView else { return }
            let moved = scrolledTo != clip.bounds.origin
            scrolledTo = clip.bounds.origin
            DispatchQueue.main.async { [weak self, weak tv] in
                if moved { self?.onScroll?() }
                if let tv { self?.reportVisibility(in: tv) }
            }
        }

        @MainActor private func reportVisibility(in tv: NSTextView) {
            guard let mark = tintMark, !mark.isHidden, !mark.hitRect.isNull else { onTintVisible?(true); return }
            onTintVisible?(tv.visibleRect.intersects(mark.hitRect))
        }

        /// Scrolls the underlined token into view, then opens the box at it: two turns later, after
        /// the scroll's own report (which closes the box).
        @MainActor func reveal(in tv: NSTextView) {
            DispatchQueue.main.async { [weak self, weak tv] in
                guard let self, let tv, let range = lastPlace, tinted != nil else { return }
                tv.scrollRangeToVisible(range)
                DispatchQueue.main.async { [weak self, weak tv] in
                    guard let self, let tv, let rect = tintOnScreen(in: tv) else { return }
                    onTintClick?(rect)
                }
            }
        }

        func textDidChange(_ note: Notification) {
            guard let tv = note.object as? NSTextView else { return }
            // typing over a flash ends it: its range no longer names the same text
            if let fade {
                fade.cancel()
                self.fade = nil
                if let layout = tv.textLayoutManager { layout.removeRenderingAttribute(.backgroundColor, for: layout.documentRange) }
            }
            // so does the underline, until a render of the new text finds its own
            tint(nil, flowing: false, in: tv)
            // equal after updateNSView's replace: writing it would touch the model mid-update
            guard text.wrappedValue != tv.string else { return }
            text.wrappedValue = tv.string
            onEdit?()
        }

        /// The span lit in the glyph's top colour, turning to its bottom one as it fades out
        /// over a second: the eye finds what the repair wrote (HIG generative-ai.md:16, 34).
        /// A fade, not a motion: the same under Reduce Motion. Rendering attributes, not the
        /// text storage: no undo step, no restyle.
        @MainActor func flash(_ mark: EditorMark, in tv: NSTextView) {
            flashed = mark.id
            guard let layout = tv.textLayoutManager, let range = textRange(mark.range, in: tv) else { return }
            fade?.cancel()
            fade = Task { @MainActor [weak tv] in
                let begin = ContinuousClock.now, hold = 0.25
                while !Task.isCancelled, let tv {
                    let t = min(1, (ContinuousClock.now - begin) / .seconds(1))
                    let u = max(0, (t - hold) / (1 - hold))
                    let alpha = 0.5 * (1 - u * u * (3 - 2 * u)) // smoothstep down
                    let colour = NSColor(srgbRed: (0x9B + (0x22 - 0x9B) * t) / 255, green: (0xEB + (0x96 - 0xEB) * t) / 255,
                                         blue: (0x66 + (0xD8 - 0x66) * t) / 255, alpha: alpha)
                    layout.setRenderingAttributes([.backgroundColor: colour], for: range)
                    redraw(tv)
                    if t >= 1 { break }
                    try? await Task.sleep(for: .milliseconds(16))
                }
                guard !Task.isCancelled else { return }
                layout.removeRenderingAttribute(.backgroundColor, for: range)
                if let tv { redraw(tv) }
            }
        }

        /// Squiggles `range` (nil: nothing) in the error red. The wave draws in from the token's
        /// start when the error moves to a new place (HIG motion.md:15, brief and precise), and
        /// shows at once when it comes back to the same one: an error shows at nearly every pause
        /// while typing (motion.md:16); at once too under Reduce Motion (accessibility.md:96).
        /// Flowing while a repair of it runs (motion.md:4, "conveying status").
        @MainActor func tint(_ range: NSRange?, flowing: Bool, in tv: NSTextView) {
            let new = range.flatMap { textRange($0, in: tv) }
            if new != tinted {
                tinted = new
                let slide = range != nil && range != lastPlace && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                if let range { lastPlace = range }
                place(in: tv, slide: slide)
                DispatchQueue.main.async { [weak self, weak tv] in if let tv { self?.reportVisibility(in: tv) } }
                // VoiceOver cannot point at the underline: the same box from the editor's actions
                tv.setAccessibilityCustomActions(tinted == nil ? [] : [NSAccessibilityCustomAction(name: "Show the error") { [weak self, weak tv] in
                    MainActor.assumeIsolated {
                        guard let self, let tv, let rect = self.tintOnScreen(in: tv) else { return false }
                        self.onTintClick?(rect)
                        return true
                    }
                }])
            }
            let flow = flowing && tinted != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            tintMark?.flow(flow)
        }

        @MainActor private func place(in tv: NSTextView, slide: Bool) {
            guard let range = tinted, let layout = tv.textLayoutManager else { tintMark?.isHidden = true; track(nil, in: tv); return }
            let mark = tintMark ?? {
                let m = SpanMark(frame: tv.bounds)
                m.autoresizingMask = [.width, .height]
                // below the views TextKit 2 draws the text and the selection in
                tv.addSubview(m, positioned: .below, relativeTo: nil)
                tintMark = m
                return m
            }()
            layout.ensureLayout(for: range)
            let (lines, boxes, hit) = measure(range, in: tv)
            mark.segments = lines
            mark.boxes = boxes
            mark.hitRect = hit
            mark.isHidden = false
            track(hit, in: tv)
            relight()
            if slide { mark.slide() }
        }

        /// The wave's lines and the token's rectangles for `range`, in the text view's
        /// coordinates (segment frames are in the text container's): one per line of the token.
        @MainActor private func measure(_ range: NSTextRange, in tv: NSTextView) -> (lines: [SpanMark.Segment], boxes: [CGRect], hit: CGRect) {
            guard let layout = tv.textLayoutManager else { return ([], [], .null) }
            let origin = tv.textContainerOrigin
            var hit = CGRect.null, lines: [SpanMark.Segment] = [], boxes: [CGRect] = []
            layout.enumerateTextSegments(in: range, type: .highlight, options: []) { _, rect, _, _ in
                let r = rect.offsetBy(dx: origin.x, dy: origin.y)
                lines.append(.init(x0: r.minX, x1: r.maxX, y: r.maxY - CodeEditor.squiggleCentre))
                boxes.append(r)
                hit = hit.union(r)
                return true
            }
            return (lines, boxes, hit)
        }

        /// The squiggle shown now: its lines and the span under them.
        @MainActor fileprivate func squiggle() -> (lines: [SpanMark.Segment], range: NSRange)? {
            guard let mark = tintMark, !mark.isHidden, tinted != nil, let range = lastPlace, !mark.segments.isEmpty else { return nil }
            return (mark.segments, range)
        }

        /// A repair landed over the squiggle: a copy of it settles into a straight line under
        /// the span as the repair left it, turning the fix's green, and fades (while the flash
        /// lights what was written). Under Reduce Motion it only changes colour and fades.
        @MainActor fileprivate func settle(_ was: (lines: [SpanMark.Segment], range: NSRange), from old: String, in tv: NSTextView) {
            let now = Repair.carried(was.range, from: old, to: tv.string)
            var target: [SpanMark.Segment] = []
            if let range = textRange(now, in: tv), let layout = tv.textLayoutManager {
                layout.ensureLayout(for: range)
                target = measure(range, in: tv).lines
            }
            let ghost = SpanMark(frame: tv.bounds)
            ghost.autoresizingMask = [.width, .height]
            tv.addSubview(ghost, positioned: .below, relativeTo: nil)
            ghost.segments = was.lines
            ghost.settle(to: target, still: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) { [weak ghost] in ghost?.removeFromSuperview() }
        }

        /// After a rendering attribute changes with no text change. TextKit 2 draws the text in
        /// views below the text view, which its own needsDisplay does not reach: the change
        /// showed in cacheDisplay but not on screen.
        @MainActor private func redraw(_ view: NSView) {
            view.needsDisplay = true
            view.subviews.forEach(redraw)
        }

        /// A non-empty span of the text view's text, in TextKit 2's terms.
        @MainActor private func textRange(_ range: NSRange, in tv: NSTextView) -> NSTextRange? {
            guard range.length > 0, NSMaxRange(range) <= (tv.string as NSString).length,
                  let content = tv.textLayoutManager?.textContentManager,
                  let start = content.location(content.documentRange.location, offsetBy: range.location),
                  let end = content.location(start, offsetBy: range.length) else { return nil }
            return NSTextRange(location: start, end: end)
        }

        // the documented place to restyle: after an edit, before layout
        func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions,
                         range _: NSRange, changeInLength _: Int) {
            guard mask.contains(.editedCharacters) else { return }
            let all = NSRange(location: 0, length: storage.length)
            storage.setAttributes([.font: Theme.code, .foregroundColor: NSColor.textColor], range: all)
            for (range, kind) in LaTeXSyntax.tokens(in: storage.string) {
                storage.addAttribute(.foregroundColor, value: Theme.syntax(kind), range: range)
                if kind == .comment { storage.addAttribute(.font, value: Theme.codeItalic, range: range) }
            }
        }
    }
}

/// A span the editor flashes once, as a repair lands; each mark is new, even over the same span.
struct EditorMark: Equatable {
    let range: NSRange
    let id = UUID()
}

/// A span of `text`, tinted only while the editor holds that very text.
struct EditorSpan: Equatable {
    let range: NSRange
    let text: String
}

/// The squiggle, a layer of its own so Core Animation runs the draw-in and the flow (no redraw
/// per frame), over the fill that lights the token.
private final class SpanMark: NSView {
    let shape = CAShapeLayer()
    let fill = CAShapeLayer()
    /// The underlined token, for clicks: the line alone has no area.
    var hitRect = CGRect.null
    override init(frame: NSRect) {
        super.init(frame: frame)
        // hosted, created here: the path is set before the view is first displayed. No implicit
        // 0.25 s animations on path, colour, hiding
        let host = CALayer()
        for l in [host, fill, shape] {
            l.actions = ["path": NSNull(), "strokeColor": NSNull(), "fillColor": NSNull(), "strokeEnd": NSNull(), "hidden": NSNull(),
                         "bounds": NSNull(), "position": NSNull(), "opacity": NSNull(), "sublayers": NSNull()]
        }
        shape.fillColor = nil
        shape.lineWidth = 1.5
        shape.lineCap = .round
        shape.lineJoin = .round
        fill.opacity = 0
        host.addSublayer(fill)
        host.addSublayer(shape)
        layer = host
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError("not from a nib") }
    // the text view's coordinates, downward; AppKit flips the layer to match
    override var isFlipped: Bool { true }
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        for l in [fill, shape] { l.frame = CGRect(origin: .zero, size: size) }
    }
    // a hosted layer gets no updateLayer: resolve the adaptive colours for the view's appearance
    override func viewDidChangeEffectiveAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            shape.strokeColor = Theme.errorLine.cgColor
            fill.fillColor = Theme.errorSpan.cgColor
        }
    }
    override func viewDidMoveToWindow() { viewDidChangeEffectiveAppearance() }
    // clicks and the I-beam belong to the text
    override func hitTest(_: NSPoint) -> NSView? { nil }

    /// The token's rectangles, one per line: the fill, rounded and a little wider.
    var boxes: [CGRect] = [] {
        didSet {
            let path = CGMutablePath()
            for r in boxes { path.addRoundedRect(in: r.insetBy(dx: -1.5, dy: 0), cornerWidth: 3, cornerHeight: 3) }
            fill.path = path
        }
    }

    /// The fill fades in or out like the panel's hover (Motion.hover): a fade, not a motion.
    func lit(_ on: Bool) {
        let to: Float = on ? 1 : 0
        guard fill.opacity != to else { return }
        let a = CABasicAnimation(keyPath: "opacity")
        (a.fromValue, a.toValue, a.duration) = (fill.presentation()?.opacity ?? fill.opacity, to, 0.15)
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        fill.opacity = to
        fill.add(a, forKey: "lit")
    }

    /// Drawn from the token's start to its end, on the panel's curve.
    func slide() {
        let a = CABasicAnimation(keyPath: "strokeEnd")
        (a.fromValue, a.toValue, a.duration) = (0, 1, Motion.unfoldDuration)
        let c = Motion.curve.map(Float.init)
        a.timingFunction = CAMediaTimingFunction(controlPoints: c[0], c[1], c[2], c[3])
        shape.add(a, forKey: "slide")
    }

    func flow(_ on: Bool) {
        guard on != (shape.animation(forKey: "flow") != nil) else { return }
        guard on else { shape.removeAnimation(forKey: "flow"); return }
        // a wave travelling in reading direction: the phase steps back a full turn, each point
        // only moving up and down
        let a = CAKeyframeAnimation(keyPath: "path")
        a.values = (0...12).map { Self.squiggle(segments, phase: -2 * .pi * CGFloat($0) / 12) }
        a.duration = 0.6
        a.calculationMode = .linear
        a.repeatCount = .infinity
        shape.add(a, forKey: "flow")
    }

    /// Where the wave runs: one line of the token each.
    struct Segment { let x0: CGFloat, x1: CGFloat, y: CGFloat }
    var segments: [Segment] = [] {
        didSet {
            shape.path = Self.squiggle(segments, phase: 0)
            // a flow running keeps the old place's paths: restart it on the new ones
            if shape.animation(forKey: "flow") != nil { flow(false); flow(true) }
        }
    }

    static let wavelength = 8.0, amplitude = 1.25

    /// A sine along each segment, its wavelength stretched to fit whole half-waves, so it ends
    /// where the token does. Sampled every half point: the same points at every phase, which is
    /// what lets Core Animation interpolate between phases. With `target`, the same points
    /// spread over the target's line instead (a segment each, the last reused), so a wave can
    /// turn into another line.
    static func squiggle(_ segments: [Segment], phase: CGFloat, amplitude: CGFloat = amplitude, target: [Segment] = []) -> CGPath {
        let path = CGMutablePath()
        for (n, s) in segments.enumerated() {
            let t = target.isEmpty ? s : target[min(n, target.count - 1)]
            let w = s.x1 - s.x0, halves = max(2, (2 * w / wavelength).rounded()), k = .pi * halves / w
            let steps = max(4, Int((2 * w).rounded()))
            for i in 0...steps {
                let f = CGFloat(i) / CGFloat(steps), x = s.x0 + w * f
                // flipped: minus is up
                let p = CGPoint(x: t.x0 + (t.x1 - t.x0) * f, y: t.y - amplitude * sin(k * (x - s.x0) + phase))
                i == 0 ? path.move(to: p) : path.addLine(to: p)
            }
        }
        return path
    }

    /// The wave flattens onto `target` (where the span went; none: in place) on the panel's
    /// curve, turning the fix's green, then fades; `still`: colour and fade only.
    func settle(to target: [Segment], still: Bool, done: @escaping @MainActor () -> Void) {
        let from = shape.path
        let to = still ? from : Self.squiggle(segments, phase: 0, amplitude: 0, target: target)
        var green = shape.strokeColor
        effectiveAppearance.performAsCurrentDrawingAppearance { green = Theme.fixGreen.cgColor }
        let c = Motion.curve.map(Float.init)
        let curve = CAMediaTimingFunction(controlPoints: c[0], c[1], c[2], c[3])
        let move = Motion.unfoldDuration, total = move + 0.35
        func step(_ key: String, _ a: Any?, _ b: Any?, begin: Double = 0, length: Double = move) -> CABasicAnimation {
            let x = CABasicAnimation(keyPath: key)
            (x.fromValue, x.toValue, x.beginTime, x.duration, x.timingFunction) = (a, b, begin, length, curve)
            x.fillMode = .both
            return x
        }
        let group = CAAnimationGroup()
        group.animations = [step("path", from, to), step("strokeColor", shape.strokeColor, green),
                            step("opacity", 1, 0, begin: move * 0.6, length: total - move * 0.6)]
        group.duration = total
        // the end state as the model's, so nothing jumps back when the group ends
        (shape.path, shape.strokeColor, shape.opacity) = (to, green, 0)
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { done() } }
        shape.add(group, forKey: "settle")
        CATransaction.commit()
    }
}

extension NSTextView {
    /// ⌘/ (Edit menu): comment or uncomment the selected lines. Through shouldChangeText and
    /// didChangeText, so it is undoable and the binding hears about it. Not in a text field
    /// (font size, TeX folder, arguments, font search), whose field editor is an NSTextView too.
    @objc func hbarToggleComment(_: Any?) {
        guard !isFieldEditor else { return }
        let lines = (string as NSString).lineRange(for: selectedRange())
        var old = (string as NSString).substring(with: lines)
        let newline = old.hasSuffix("\n")
        if newline { old.removeLast() }
        let new = LaTeXSyntax.toggleComment(old) + (newline ? "\n" : "")
        guard shouldChangeText(in: lines, replacementString: new) else { return }
        textStorage?.replaceCharacters(in: lines, with: new)
        didChangeText()
        setSelectedRange(NSRange(location: lines.location, length: (new as NSString).length - (newline ? 1 : 0)))
    }
}
