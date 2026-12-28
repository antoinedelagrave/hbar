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
    /// A span tinted while the text is still the one it was found in (where TeX stopped).
    var tint: EditorSpan?
    /// The tint breathes: a repair of it is running.
    var breathing = false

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
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let tv = scroll.documentView as! NSTextView
        replaceText(in: tv)
        // after the text it lies in
        if let mark, mark.id != context.coordinator.flashed { context.coordinator.flash(mark, in: tv) }
        context.coordinator.tint(tint?.text == tv.string ? tint?.range : nil, breathing: breathing, in: tv)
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
        let text: Binding<String>
        init(text: Binding<String>) { self.text = text }
        /// The last mark flashed, and its fade while it runs.
        var flashed: UUID?
        private var fade: Task<Void, Never>?
        /// The span tinted now, and its mark behind the text.
        private var tinted: NSTextRange?
        private var tintMark: SpanMark?

        func textDidChange(_ note: Notification) {
            guard let tv = note.object as? NSTextView else { return }
            // typing over a flash ends it: its range no longer names the same text
            if let fade {
                fade.cancel()
                self.fade = nil
                if let layout = tv.textLayoutManager { layout.removeRenderingAttribute(.backgroundColor, for: layout.documentRange) }
            }
            // so does the tint, until a render of the new text finds its own
            tint(nil, breathing: false, in: tv)
            // equal after updateNSView's replace: writing it would touch the model mid-update
            guard text.wrappedValue != tv.string else { return }
            text.wrappedValue = tv.string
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

        /// Tints `range` (nil: nothing) in the error red, behind the text, rounded (a rendering
        /// attribute only fills rectangles). Breathing while a repair of it runs (HIG motion.md:4,
        /// "conveying status"; sf-symbols.md:82, breathe for an activity taking place); still
        /// otherwise, as an error shows at nearly every pause while typing (motion.md:16), and
        /// under Reduce Motion (accessibility.md:96).
        @MainActor func tint(_ range: NSRange?, breathing: Bool, in tv: NSTextView) {
            let new = range.flatMap { textRange($0, in: tv) }
            if new != tinted {
                tinted = new
                place(in: tv)
            }
            let breathe = breathing && tinted != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            tintMark?.breathe(breathe)
        }

        @MainActor private func place(in tv: NSTextView) {
            guard let range = tinted, let layout = tv.textLayoutManager else { tintMark?.isHidden = true; return }
            let mark = tintMark ?? {
                let m = SpanMark(frame: tv.bounds)
                m.autoresizingMask = [.width, .height]
                // below the views TextKit 2 draws the text and the selection in
                tv.addSubview(m, positioned: .below, relativeTo: nil)
                tintMark = m
                return m
            }()
            layout.ensureLayout(for: range)
            let path = CGMutablePath(), origin = tv.textContainerOrigin
            // segment frames are in the text container's coordinates
            layout.enumerateTextSegments(in: range, type: .highlight, options: []) { _, rect, _, _ in
                let r = rect.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: -1.5, dy: 0)
                path.addRoundedRect(in: r, cornerWidth: 3, cornerHeight: 3)
                return true
            }
            mark.shape.path = path
            mark.isHidden = false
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

/// The tint's shape, a layer of its own so Core Animation runs the breathing (no redraw per frame).
private final class SpanMark: NSView {
    let shape = CAShapeLayer()
    override init(frame: NSRect) {
        super.init(frame: frame)
        // hosted, created here: the path is set before the view is first displayed. No implicit
        // 0.25 s animations on path, colour, hiding
        shape.actions = ["path": NSNull(), "fillColor": NSNull(), "hidden": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer = shape
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError("not from a nib") }
    // the text view's coordinates, downward; AppKit flips the layer to match
    override var isFlipped: Bool { true }
    // a hosted layer gets no updateLayer: resolve the adaptive red for the view's appearance
    override func viewDidChangeEffectiveAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance { shape.fillColor = Theme.errorSpan.cgColor }
    }
    override func viewDidMoveToWindow() { viewDidChangeEffectiveAppearance() }
    // clicks and the I-beam belong to the text
    override func hitTest(_: NSPoint) -> NSView? { nil }

    func breathe(_ on: Bool) {
        guard on != (shape.animation(forKey: "breathe") != nil) else { return }
        guard on else { shape.removeAnimation(forKey: "breathe"); return }
        let a = CABasicAnimation(keyPath: "opacity")
        (a.fromValue, a.toValue, a.duration) = (1, 0.35, 0.9)
        a.autoreverses = true
        a.repeatCount = .infinity
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        shape.add(a, forKey: "breathe")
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
