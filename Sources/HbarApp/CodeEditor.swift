import AppKit
import HbarCore
import SwiftUI

/// A plain NSTextView rather than SwiftUI's TextEditor: TextEditor cannot colour text on
/// macOS 14, and it turns on smart quotes and dashes, which corrupt LaTeX (`` and --).
struct CodeEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        let tv = scroll.documentView as! NSTextView
        tv.isRichText = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.drawsBackground = false
        tv.font = Theme.code
        tv.textColor = NSColor(Theme.text)
        tv.insertionPointColor = NSColor(Theme.text)
        tv.selectedTextAttributes = [.backgroundColor: NSColor(Theme.selection)]
        tv.textContainerInset = NSSize(width: 2, height: 6)
        tv.delegate = context.coordinator
        tv.textStorage?.delegate = context.coordinator
        tv.string = text
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let tv = scroll.documentView as! NSTextView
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

        func textDidChange(_ note: Notification) {
            // equal after updateNSView's replace: writing it would touch the model mid-update
            guard let tv = note.object as? NSTextView, text.wrappedValue != tv.string else { return }
            text.wrappedValue = tv.string
        }

        // the documented place to restyle: after an edit, before layout
        func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions,
                         range _: NSRange, changeInLength _: Int) {
            guard mask.contains(.editedCharacters) else { return }
            let all = NSRange(location: 0, length: storage.length)
            storage.setAttributes([.font: Theme.code, .foregroundColor: NSColor(Theme.text)], range: all)
            for (range, kind) in LaTeXSyntax.tokens(in: storage.string) {
                storage.addAttribute(.foregroundColor, value: NSColor(Theme.syntax(kind)), range: range)
                if kind == .comment { storage.addAttribute(.font, value: Theme.codeItalic, range: range) }
            }
        }
    }
}

extension NSTextView {
    /// ⌘/ (Edit menu): comment or uncomment the selected lines. Through shouldChangeText and
    /// didChangeText, so it is undoable and the binding hears about it.
    @objc func hbarToggleComment(_: Any?) {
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
