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

        func textDidChange(_ note: Notification) {
            guard let tv = note.object as? NSTextView else { return }
            // typing over a flash ends it: its range no longer names the same text
            if let fade {
                fade.cancel()
                self.fade = nil
                if let layout = tv.textLayoutManager { layout.removeRenderingAttribute(.backgroundColor, for: layout.documentRange) }
            }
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
            guard mark.range.length > 0, NSMaxRange(mark.range) <= (tv.string as NSString).length,
                  let layout = tv.textLayoutManager, let content = layout.textContentManager,
                  let start = content.location(content.documentRange.location, offsetBy: mark.range.location),
                  let end = content.location(start, offsetBy: mark.range.length),
                  let range = NSTextRange(location: start, end: end) else { return }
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
                    tv.needsDisplay = true
                    if t >= 1 { break }
                    try? await Task.sleep(for: .milliseconds(16))
                }
                guard !Task.isCancelled else { return }
                layout.removeRenderingAttribute(.backgroundColor, for: range)
                tv?.needsDisplay = true
            }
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
