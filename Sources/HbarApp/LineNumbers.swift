import AppKit

/// Line numbers beside a code editor: the scroll view's vertical ruler, numbering logical lines
/// (a wrapped line keeps one number) from TextKit 2's layout fragments, so the text view stays on
/// TextKit 2 (the marks need it). Draws only the numbers, in the tertiary label colour (HIG
/// color.md:103, of lesser importance than a secondary label): the secondary one is the hints'
/// placeholder grey and competed with the code. About 2:1 on the cards; Increase Contrast
/// raises it to 4.4-5.3:1 (accessibility.md:31). The card behind is the editor's.
final class LineNumbers: NSRulerView {
    private weak var textView: NSTextView?
    private let font = NSFont.monospacedDigitSystemFont(ofSize: Theme.code.pointSize, weight: .regular)

    init(scroll: NSScrollView, textView: NSTextView) {
        self.textView = textView
        // no clientView: NSTextView, as a ruler's client, takes a click on it for a tab stop
        super.init(scrollView: scroll, orientation: .verticalRuler)
        clipsToBounds = true // macOS 14+ lets a view draw past its bounds, over the panel
        // an element, labelled: hidden (setAccessibilityElement(false)), the scroll view dropped
        // the text view from its accessibility children too (CodeEditor lists only the text)
        setAccessibilityLabel("Line numbers")
        fit()
    }
    required init(coder: NSCoder) { fatalError("not used") }

    override func mouseDown(with _: NSEvent) {}

    /// Paragraph breaks before `end` (UTF-16 offset), as TextKit 2 splits paragraphs: LF, CR,
    /// CRLF (one break), U+2029. Not U+0085: NSString breaks a paragraph there, TextKit 2 does
    /// not, and every number below it read one too high.
    static func breaks(in text: String, before end: Int) -> Int {
        var n = 0, i = 0, cr = false
        for u in text.utf16 {
            guard i < end else { break }
            switch u {
            case 10: if !cr { n += 1 }
            case 13, 0x2029: n += 1
            default: break
            }
            cr = u == 13
            i += 1
        }
        return n
    }

    /// Room for the widest number, two digits at least, so the text does not shift at line 10.
    func fit() {
        let text = textView?.string ?? ""
        let digits = max(2, String(Self.breaks(in: text, before: text.utf16.count) + 1).count)
        let width = ceil(("0" as NSString).size(withAttributes: [.font: font]).width * CGFloat(digits)) + 10
        if ruleThickness != width { ruleThickness = width }
    }

    override func draw(_: NSRect) {
        // not super: it fills a background and draws a ruler's edge
        guard let tv = textView, let layout = tv.textLayoutManager, let content = layout.textContentManager else { return }
        let text = tv.string
        let origin = convert(NSPoint.zero, from: tv).y + tv.textContainerOrigin.y
        let visible = convert(tv.visibleRect, from: tv)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.tertiaryLabelColor]
        /// On the line's baseline, whatever the editor's font: NSString draws its top at y.
        func number(_ n: Int, baseline: CGFloat) {
            let s = "\(n)" as NSString
            s.draw(at: NSPoint(x: bounds.maxX - 6 - s.size(withAttributes: attrs).width, y: baseline - font.ascender), withAttributes: attrs)
        }
        func baseline(_ line: NSTextLineFragment, fragmentTop: CGFloat) -> CGFloat {
            fragmentTop + line.typographicBounds.minY + line.glyphOrigin.y
        }
        // from the first visible paragraph, not the document's start: after an edit restyles the
        // whole text, laying out every line above the view cost ~19 us a line per keystroke
        let inContainer = tv.visibleRect.offsetBy(dx: -tv.textContainerOrigin.x, dy: -tv.textContainerOrigin.y)
        layout.ensureLayout(for: inContainer)
        let start = layout.textLayoutFragment(for: CGPoint(x: 0, y: max(0, inContainer.minY)))?.rangeInElement.location
            ?? layout.documentRange.location
        var line = Self.breaks(in: text, before: content.offset(from: content.documentRange.location, to: start)) + 1
        var lastEnd = 0
        var emptyLast: CGFloat? // the empty line after a final break: an extra line fragment of the last paragraph
        layout.enumerateTextLayoutFragments(from: start, options: [.ensuresLayout]) { fragment in
            let top = origin + fragment.layoutFragmentFrame.minY
            let lines = fragment.textLineFragments
            if let first = lines.first, top + fragment.layoutFragmentFrame.height >= visible.minY {
                number(line, baseline: baseline(first, fragmentTop: top))
            }
            lastEnd = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.endLocation)
            emptyLast = lines.count > 1 && lines.last?.characterRange.length == 0 ? lines.last.map { baseline($0, fragmentTop: top) } : nil
            line += 1
            return top <= visible.maxY
        }
        let length = text.utf16.count
        if length == 0 {
            number(1, baseline: origin + (tv.font ?? font).ascender) // where typing puts the first line
        } else if lastEnd == length, let y = emptyLast {
            number(line, baseline: y)
        }
    }
}
