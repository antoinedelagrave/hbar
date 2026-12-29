import AppKit
import HbarCore
import SwiftUI

extension Model {
    /// The repair chip under the reason, while a rule or the model can help and no repair waits
    /// (`working` while it runs; `model`: a TeX error, which the model is asked about); nil hides it.
    var repairOffer: (working: Bool, model: Bool)? {
        guard repair == nil, !checkingRules, let problem = repairable?.problem, repairNote == nil, openError == nil else { return nil }
        if case .unresolved = problem { return (repairing, false) }
        return (repairing, true)
    }

    /// A TeX or reopen error (red), or the references that print ?? (muted).
    var issueMessage: (text: String, isError: Bool)? {
        if let error = openError ?? error ?? (hotKeyFailed ? "\(shortcut.label) could not be registered. Open Hbar from the menu bar icon" : nil) {
            return (error, true)
        }
        if case .unresolved(let keys)? = repairable?.problem {
            // compiles, but a single equation has nothing to refer to: TeX prints ??
            return ("Unresolved: \(keys.joined(separator: ", "))", false)
        }
        return nil
    }

    /// Something to say and no underlined token to open it from: a message with no place in the
    /// source (hidden until asked), an error whose token is scrolled out of view, or a repair
    /// waiting for Accept or Revert after the box closed.
    var indicatorShown: Bool { (issueMessage != nil || repair != nil) && (errorSpan == nil || !errorInView) && boxAnchor == nil }
}

/// Opens the error box from the preview's corner, for what has no place in view in the source:
/// an error scrolled away is brought into view first, and the box opens at it.
struct IssueIndicator: View {
    let model: Model
    @ViewState private var anchor = AnchorView()

    var body: some View {
        let isError = model.repair == nil && model.issueMessage?.isError == true
        let offView = model.errorSpan != nil && !model.errorInView
        Button { offView ? model.revealError() : model.pinBox(at: anchor.screenFrame) } label: {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(isError ? Theme.error : Theme.textMuted)
        }
        .buttonStyle(.borderless)
        .background(AnchorReader(view: anchor))
        .help(offView ? "Show the error" : model.repair != nil ? "Show the repair" : "Show the message")
        .accessibilityLabel(offView ? "Show the error" : model.repair != nil ? "Show the repair" : "Show the message")
    }
}

/// A view's frame on screen, for a SwiftUI control to anchor the error box at itself; and the
/// way back, from screen to the view's own (SwiftUI's) coordinates.
final class AnchorView: NSView {
    override var isFlipped: Bool { true }
    // it only measures: clicks go to what is drawn under or over it (one laid over the whole
    // panel took every click, the Quit button's too)
    override func hitTest(_: NSPoint) -> NSView? { nil }
    var screenFrame: NSRect? { window.map { $0.convertToScreen(convert(bounds, to: nil)) } }
    func local(_ screen: NSRect) -> CGRect? { window.map { convert($0.convertFromScreen(screen), from: nil) } }
}

private struct AnchorReader: NSViewRepresentable {
    let view: AnchorView
    func makeNSView(context _: Context) -> AnchorView { view }
    func updateNSView(_: AnchorView, context _: Context) {}
}

/// The error box inside the panel, right under the squiggled token and aligned with its start
/// (Antidote's boxes), or with its end near the panel's right edge. Over the panel's whole
/// content, so the box can leave the editor; only the box takes clicks.
struct BoxLayer: View {
    let model: Model
    @ViewState private var space = AnchorView()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Below the token's line: clear of the squiggle's trough.
    static let gap = 4.0
    /// The widest the box gets: the reason's width and its paddings.
    static let widest = ErrorBox.reasonWidth + 20

    var body: some View {
        GeometryReader { geo in
            if let anchor = model.boxAnchor, let span = space.local(anchor) {
                // held by the edge aligned with the token, so it can grow without moving it
                let right = span.minX + Self.widest <= geo.size.width
                BoxPlacement(token: span, right: right, gap: Self.gap) {
                    ErrorBox(model: model)
                        .boxCard()
                        .background(AnchorReader(view: model.boxView))
                        .onHover { model.hover(box: $0) }
                        .onDisappear { model.hover(box: false) }
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: right ? .topLeading : .topTrailing)))
            }
        }
        .background(AnchorReader(view: space))
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : Motion.unfold, value: model.boxAnchor)
    }
}

/// The box under the token, its start at the token's start (`right`) or its end at the token's
/// end, then moved as little as keeps it in the panel, and no wider than the panel: a long fix
/// shortens instead of running off the edge. Above the token when it does not fit under it
/// (a short preview), else held at the panel's bottom.
private struct BoxPlacement: Layout {
    let token: CGRect
    let right: Bool
    let gap: Double
    /// From the panel's edges: the card's shadow stays inside.
    static let margin = 6.0

    func sizeThatFits(proposal: ProposedViewSize, subviews _: Subviews, cache _: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        guard let box = subviews.first else { return }
        let room = max(0, bounds.width - 2 * Self.margin)
        let width = min(box.sizeThatFits(.unspecified).width, room)
        let x = min(max(right ? token.minX : token.maxX - width, Self.margin), Self.margin + room - width)
        let height = box.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        let bottom = bounds.height - Self.margin
        let below = token.maxY + gap, above = token.minY - gap - height
        let y = below + height <= bottom ? below : above >= Self.margin ? above : max(Self.margin, bottom - height)
        box.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y),
                  proposal: ProposedViewSize(width: width, height: nil))
    }
}

/// Its subviews side by side, all as wide as the widest one's ideal, filling the width they
/// are given: a row of chips that never cuts a label to share the width equally.
private struct EqualWidths: Layout {
    let spacing: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let ideals = subviews.map { $0.sizeThatFits(.unspecified) }
        let widest = ideals.map(\.width).max() ?? 0
        let gaps = spacing * Double(max(0, subviews.count - 1))
        return CGSize(width: proposal.width ?? widest * Double(subviews.count) + gaps,
                      height: ideals.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let gaps = spacing * Double(max(0, subviews.count - 1))
        let cell = max(0, (bounds.width - gaps) / Double(max(1, subviews.count)))
        for (i, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + Double(i) * (cell + spacing), y: bounds.midY), anchor: .leading,
                          proposal: ProposedViewSize(width: cell, height: bounds.height))
        }
    }
}

/// Wraps its content at `width` and is as wide as what it wrapped to: a short reason keeps the
/// box small (a maxWidth frame fills the whole width whatever the text).
private struct Capped: Layout {
    let width: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: min(proposal.width ?? width, width), height: nil)) ?? .zero
    }
    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

private extension View {
    /// A solid card with a hairline and a soft shadow (Antidote's boxes): it sits over code,
    /// which showed through glass behind its words.
    func boxCard() -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return background(Theme.card, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.border, lineWidth: 1))
            .shadow(color: .black.opacity(0.14), radius: 6, y: 2)
    }
}

/// The error box's content (BoxLayer places it), after Antidote: the fix itself as a button
/// (the rules' repair, in green: what it writes, or what it removes struck through) and Fix
/// beside it; under a hairline, why it is an error, in a sentence (Explain; TeX's own text in
/// the tooltip), and, when no Fix applies, the repair chip. After a repair by the model or a
/// reading: Accept and the way back (generative-ai.md:34), and who wrote it.
struct ErrorBox: View {
    let model: Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    /// The reason wraps past this; the box otherwise hugs its content.
    static let reasonWidth = 260.0
    /// The typeset fix shrinks past this.
    static let typesetWidth = 140.0
    /// Shrunk below this (15 pt type to 9 pt), the typeset fix is left out: unreadable.
    static let readableScale = 0.6
    /// The top row's height, the fix cell's and the chips' alike.
    static let rowHeight = 30.0

    var body: some View {
        let top = topRow
        VStack(alignment: .leading, spacing: 0) {
            if let top {
                top.frame(height: Self.rowHeight)
                Divider()
            }
            below
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
        }
        // its ideal height; its width, the ideal or the panel's (BoxPlacement)
        .fixedSize(horizontal: false, vertical: true)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : Motion.unfold, value: model.repair != nil)
    }

    private var topRow: AnyView? {
        if let repair = model.repair {
            return AnyView(EqualWidths(spacing: 6) {
                // the chips share the row, each as wide as the widest label: never cut, whatever
                // the line under them
                Group {
                    Button(action: model.acceptRepair) { Text("Accept").frame(maxWidth: .infinity) }
                        .help("Keep the repair. Check it first: a repair that compiles can still be wrong.")
                    if repair.proposals.count > 1 {
                        Button(action: model.showOtherRepair) { Text("Other").frame(maxWidth: .infinity) }
                            .help("The source reads two ways: show the other repair")
                    }
                    Button(action: model.revertRepair) { Text("Revert").frame(maxWidth: .infinity) }
                        .help("Back to: " + repair.original.prefix(80) + (repair.original.count > 80 ? "…" : ""))
                }
                .buttonStyle(Chip(selected: true))
            }
            .padding(.horizontal, 6))
        }
        if let fix = model.quickFixLabel, !model.repairing {
            return AnyView(HStack(spacing: 0) {
                Button(action: model.applyQuickFix) {
                    HStack(spacing: 10) {
                        Text(fix.text)
                            .font(Font(Theme.code).weight(.semibold))
                            .strikethrough(fix.removes)
                            .foregroundStyle(Theme.fix)
                            // a long fix (a pasted environment unwrapped) shortens on one line
                            .lineLimit(1)
                            .truncationMode(.middle)
                        // what the formula becomes: the code and its output differ in LaTeX
                        if let typeset = model.quickFixImage,
                           case let scale = min(1, Self.typesetWidth / typeset.size.width, (Self.rowHeight - 4) / typeset.size.height),
                           scale >= Self.readableScale {
                            let image = Image(nsImage: typeset.image).resizable()
                            Group {
                                if scheme == .dark { image.colorInvert().hueRotation(.degrees(180)) } else { image }
                            }
                            .frame(width: typeset.size.width * scale, height: typeset.size.height * scale)
                            .accessibilityHidden(true)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(maxHeight: .infinity)
                    .background(Theme.fix.opacity(0.1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // square: a rounded fill clips the cell, leaving its corners off the card's edge and the hairline
                .hoverFill(radius: 0)
                .help(fix.removes ? "Remove it" : "Write it instead")
                .accessibilityLabel((fix.removes ? "Remove " : "Replace with ") + fix.text)
                // the cell names the fix; this says it is an action (HIG buttons.md:27)
                Button("Fix", systemImage: "checkmark", action: model.applyQuickFix)
                    .buttonStyle(Chip(selected: false))
                    // its whole label: the row was laid out narrower and cut it to "✓ …"
                    .fixedSize()
                    .padding(.horizontal, 6)
                    .help(fix.removes ? "Remove " + fix.text : "Write " + fix.text + " instead")
            })
        }
        return nil
    }

    @ViewBuilder private var below: some View {
        if let repair = model.repair {
            // AI named only when it is (generative-ai.md:10)
            Text((repair.byModel ? "Repaired by Apple Intelligence" : "Repaired")
                 + (repair.proposals.count > 1 ? " (\(repair.shown + 1) of \(repair.proposals.count))" : ""))
                .font(Theme.note)
                .foregroundStyle(Theme.textMuted)
                .fixedSize()
        } else if let message = model.issueMessage {
            let token = model.errorSpan.map { ($0.text as NSString).substring(with: $0.range) }
            Capped(width: Self.reasonWidth) {
                VStack(alignment: .leading, spacing: 2) {
                    if message.isError, let reason = Explain.reason(for: message.text, token: token, undefined: model.errorUndefined) {
                        Text(reason.title).fontWeight(.semibold).foregroundStyle(Theme.error)
                        Text(Self.styled(reason.body)).foregroundStyle(Theme.text)
                    } else {
                        Text(Self.headline(message.text)).foregroundStyle(message.isError ? Theme.error : Theme.textMuted)
                    }
                    if let note = model.repairNote {
                        Text(note).foregroundStyle(Theme.textMuted)
                    }
                    // the reason, then what to do about it (layout.md:10); the Fix, when there is
                    // one, already says it
                    if model.quickFixLabel == nil, let offer = model.repairOffer {
                        RepairChip(working: offer.working, model: offer.model, action: model.startRepair)
                            .padding(.top, 6)
                    }
                }
                .font(Theme.note)
                .textSelection(.enabled)
            }
            .help(message.text)
        }
    }

    /// The sentence's `code` spans in monospace at the sentence's size, semibold.
    private static func styled(_ body: String) -> AttributedString {
        var text = (try? AttributedString(markdown: body, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(body)
        for run in text.runs where run.inlinePresentationIntent?.contains(.code) == true {
            text[run.range].font = Font.system(.subheadline, design: .monospaced).weight(.semibold)
        }
        return text
    }

    /// TeX's first line without its "! ": what went wrong, not the template line it quotes
    /// (the full text stays in the tooltip).
    static func headline(_ text: String) -> String {
        let first = text.split(separator: "\n", maxSplits: 1).first.map(String.init) ?? text
        return first.hasPrefix("! ") ? String(first.dropFirst(2)) : first
    }
}
