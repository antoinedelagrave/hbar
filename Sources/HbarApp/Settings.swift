import AppKit
import HbarCore
import SwiftUI

/// `activate(ignoringOtherApps:)` without its deprecation warning. With no Dock icon
/// (.accessory), plain `activate()` from the panel's gear or ⌘, left the settings behind the
/// active app (macOS 14+ cooperative activation); this call brings them forward (macOS 27).
@MainActor protocol Activating { func activate(ignoringOtherApps: Bool) }
extension NSApplication: Activating {}

/// The settings window (HIG Settings > macOS): a toolbar of panes, titled after the visible
/// pane, the last pane restored, minimise and zoom dimmed. Opened by ⌘,, the App menu and the
/// panel's gear. Changes apply at once, so there is no Done.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let model: Model
    private var window: NSWindow?
    /// Called once the window has closed.
    var onClose: () -> Void = {}
    /// Whether the window is the one in use (main): a pinned panel floats above normal windows,
    /// so it steps down meanwhile and the settings stay in front of it.
    var onFront: (Bool) -> Void = { _ in }

    init(model: Model) { self.model = model }

    func show() {
        let window = window ?? make()
        self.window = window
        if !window.isVisible { centre(window) }
        (NSApp as Activating).activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// At each opening, the system's placement: centred horizontally, somewhat above the
    /// middle (`NSWindow.center()`); left where it is if already open, since the person may
    /// have moved it.
    private func centre(_ window: NSWindow) {
        window.layoutIfNeeded() // the selected pane's height first: a fresh window is 500 x 580
        window.center()
    }

    private func make() -> NSWindow {
        let tabs = Panes()
        tabs.tabStyle = .toolbar
        for pane in SettingsPane.allCases {
            // the pane reports its own height and fit() sizes the window to it: the tab
            // controller sizes the window only on a pane switch, and the hosting view's own
            // sizing grew the window for an open font list and never shrank it back (nor did
            // a hosting view's intrinsic-size changes fire inside the tab view)
            let host = PaneController(SettingsView(model: model, pane: pane))
            host.title = pane.rawValue // the window title follows the selected pane's
            host.host.rootView = SettingsView(model: model, pane: pane) { [weak self, weak host] height in
                guard let self, let host else { return }
                host.height = height
                self.fit(host)
            }
            // laid out once now, so every pane reports its height (onHeight) before its first
            // switch: the tab controller sizes the window from it in one step. Unmeasured, the
            // first visit kept the previous pane's height, then corrected it. The width must be
            // set too: at 0 the tab controller ignores the size.
            host.preferredContentSize = NSSize(width: 560, height: 0)
            host.view.frame.size = NSSize(width: 560, height: 2000)
            host.view.layoutSubtreeIfNeeded()
            let item = NSTabViewItem(viewController: host)
            item.label = pane.rawValue
            item.image = pane.image
            tabs.addTabViewItem(item)
        }
        tabs.selectedTabViewItemIndex = min(UserDefaults.standard.integer(forKey: Panes.key), SettingsPane.allCases.count - 1)
        let window = Frame(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        // no zoom-in from the centre on the first opening (the system's default for titled
        // windows); it then shows in one step, like every later opening
        window.animationBehavior = .none
        window.delegate = self
        return window
    }

    /// The window to the selected pane's height, top edge fixed, on the panel's unfold curve
    /// (a font list opening or closing); in one step under Reduce Motion.
    private func fit(_ pane: PaneController) {
        guard let window, let tabs = window.contentViewController as? NSTabViewController,
              tabs.tabViewItems[tabs.selectedTabViewItemIndex].viewController === pane,
              let content = window.contentView else {
            pane.preferredContentSize.height = pane.height // a hidden pane: for the next switch
            return
        }
        let dh = pane.height - content.frame.height
        var frame = window.frame
        frame.origin.y -= dh
        frame.size.height += dh
        guard abs(dh) >= 0.5, window.isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            pane.preferredContentSize.height = pane.height
            if abs(dh) >= 0.5 { window.setFrame(frame, display: true) }
            return
        }
        // the tab view takes preferredContentSize at once: set at the end, and follows the
        // window meanwhile (windowDidResize)
        resizes += 1
        let run = resizes
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.unfoldDuration
            let c = Motion.curve.map(Float.init)
            context.timingFunction = CAMediaTimingFunction(controlPoints: c[0], c[1], c[2], c[3])
            window.animator().setFrame(frame, display: true)
        } completionHandler: { [weak self, weak pane] in
            Task { @MainActor in
                guard let self, let pane, run == self.resizes else { return } // a newer one runs
                self.resizes = 0
                pane.preferredContentSize.height = pane.height
            }
        }
    }
    /// Counts fit's animations; 0 when none runs.
    private var resizes = 0

    /// While fit animates, the selected pane's size follows the window, so the tab view does
    /// not jump to the end height and show the pane's bottom first.
    func windowDidResize(_: Notification) {
        guard resizes > 0, let window, let tabs = window.contentViewController as? NSTabViewController,
              let content = window.contentView else { return }
        tabs.tabViewItems[tabs.selectedTabViewItemIndex].viewController?.preferredContentSize.height = content.frame.height
    }

    /// A shortcut being recorded stops when the window goes: its key monitor would swallow
    /// keys, with the old shortcut let go.
    func windowDidResignKey(_: Notification) { model.recordingShortcut = false }
    // main, not key: a sheet (Reset All) takes the keys but leaves the window main
    func windowDidBecomeMain(_: Notification) { onFront(true) }
    func windowDidResignMain(_: Notification) { onFront(false) }
    func windowWillClose(_: Notification) {
        model.recordingShortcut = false
        onFront(false)
        // after the close, so the window is gone before anything else takes the keys
        DispatchQueue.main.async { [self] in onClose() }
    }
}

/// Remembers the visible pane for next time.
private final class Panes: NSTabViewController {
    static let key = "settingsPane"

    override func tabView(_ tabView: NSTabView, didSelect item: NSTabViewItem?) {
        super.tabView(tabView, didSelect: item)
        guard let item else { return }
        UserDefaults.standard.set(tabView.indexOfTabViewItem(item), forKey: Self.key)
    }
}

/// The settings window itself: a click outside a field ends its editing (see NSWindow).
private final class Frame: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        endEditingOnClickOutside(event)
        super.sendEvent(event)
    }
}

/// A pane: its SwiftUI view hangs from the top of a clipping view at a fixed, tall height, so a
/// window resizing over several frames slides its bottom edge over the pane. A hosting view
/// following the window's height got its new size before SwiftUI laid out again: the old
/// layout showed centred in the new height, rows sliding under the toolbar.
private final class PaneController: NSViewController {
    let host: NSHostingView<SettingsView>
    /// The pane's height as laid out (SettingsView.onHeight).
    var height = 0.0
    init(_ root: SettingsView) {
        host = NSHostingView(rootView: root)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder _: NSCoder) { fatalError("not used") }

    override func loadView() {
        let clip = Flipped()
        clip.clipsToBounds = true
        host.sizingOptions = []
        host.translatesAutoresizingMaskIntoConstraints = false
        clip.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            host.topAnchor.constraint(equalTo: clip.topAnchor),
            host.heightAnchor.constraint(equalToConstant: 2000), // taller than any pane
        ])
        view = clip
    }

    /// Origin at the top: the pane stays there while the window resizes, even between two
    /// layout passes (a plain view kept it at the bottom-edge distance meanwhile).
    private final class Flipped: NSView {
        override var isFlipped: Bool { true }
    }
}

enum SettingsPane: String, CaseIterable {
    case general = "General", compilation = "Compilation", fonts = "Fonts", intelligence = "AI"

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .compilation: "hammer"
        case .fonts: "textformat"
        case .intelligence: "sparkles" // fallback only: the toolbar shows the repair glyph
        }
    }

    /// The toolbar image: an SF Symbol, or for AI the repair glyph drawn as a template,
    /// monochrome like its neighbours. A plain image is scaled to the toolbar's 28 pt slot
    /// (1.75 times its 16 pt height here), SF Symbols are not: the glyph's ink and margins are
    /// set so it lands like the hammer (ink ~22 pt tall, bottom 5 pt above the label): its thin
    /// open lines read smaller than a solid symbol of the same box, so it is a little taller
    /// than the gear's 21 pt [measured in a toolbar render; edge to edge it came out 28 pt
    /// tall, 1 pt above the label; at 19 pt it looked too small].
    @MainActor var image: NSImage? {
        guard self == .intelligence else { return NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        let canvas = NSSize(width: 18, height: 16), ink = 12.6, bottom = 2.6
        let renderer = ImageRenderer(content: FMGlyph().fill(Color.black)
            .frame(width: FMGlyph.width(height: ink), height: ink)
            .padding(.bottom, bottom)
            .frame(width: canvas.width, height: canvas.height, alignment: .bottom))
        renderer.scale = 2
        guard let cg = renderer.cgImage else { return NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
        let image = NSImage(cgImage: cg, size: canvas)
        image.isTemplate = true
        return image
    }
}

struct SettingsView: View {
    @Bindable var model: Model
    let pane: SettingsPane
    /// The pane's height as laid out, for the window to follow (SettingsWindow.fit).
    var onHeight: (Double) -> Void = { _ in }
    /// Which font list is open ("text", "math"), so only one is and Esc closes it.
    @ViewState private var openPicker: String?
    @ViewState private var showHelp = false
    /// Apple Intelligence's state for its pane, read when the pane shows and when Hbar comes
    /// back to the front.
    @ViewState private var availability = Repair.availability
    /// HIG accessibility.md:96: no motion under Reduce Motion.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Self.rowSpacing) {
            switch pane {
            case .general: general
            case .compilation: compilation
            case .fonts: fontFields
            case .intelligence: intelligence
            }
            if pane == .general {
                // no ellipsis: the confirmation asks for no more input (HIG Buttons, Menus)
                field("Defaults", symbol: "arrow.counterclockwise") {
                    Button("Reset All", action: confirmReset)
                        .buttonStyle(Chip(selected: true))
                        .disabled(model.settingsAreDefault)
                } status: { EmptyView() }
            }
            // its own row on every pane, so it sits as far below the last setting everywhere
            HStack {
                if pane == .compilation { renderStatus }
                Spacer()
                helpButton
            }
        }
        // what lies below an opening font list slides on the window's curve (fit)
        .animation(reduceMotion ? nil : Motion.unfold, value: openPicker)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(width: 560, alignment: .leading)
        // measured at its own height, even while the window is still the old one
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: Double.self) { $0.size.height } action: { onHeight($0) }
        .frame(maxHeight: .infinity, alignment: .top)
        .font(Theme.ui)
        .foregroundStyle(Theme.text)
    }

    @ViewBuilder private var general: some View {
        field("Startup", symbol: "arrow.up.forward.app") {
            Button { model.setOpensAtLogin(!model.opensAtLogin) } label: {
                HStack(spacing: 6) {
                    Image(systemName: model.opensAtLogin ? "checkmark.square.fill" : "square")
                    Text("Open at login")
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverText()
            .checkbox("Open at login", isOn: model.opensAtLogin) { model.setOpensAtLogin(!model.opensAtLogin) }
            .disabled(!model.isAppBundle)
        } status: {
            if let note = model.loginNote ?? (model.isAppBundle ? nil : "Only for Hbar.app (./make-app.sh builds it)") {
                Text(note).font(Theme.note).foregroundStyle(Theme.textMuted)
            }
        }
        field("Dock", symbol: "dock.rectangle") {
            Button { model.showsInDock.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: model.showsInDock ? "checkmark.square.fill" : "square")
                    Text("Show in Dock")
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hoverText()
            .checkbox("Show in Dock", isOn: model.showsInDock) { model.showsInDock.toggle() }
        } status: { EmptyView() }
        field("Shortcut", symbol: "command") {
            ShortcutRecorder(shortcut: model.shortcut, recording: $model.recordingShortcut) { model.shortcut = $0 }
        } status: {
            if model.hotKeyFailed && !model.recordingShortcut {
                Text("\(model.shortcut.label) could not be registered; try another").font(Theme.note).foregroundStyle(Theme.error)
            }
        }
        field("Updates", symbol: "arrow.down.circle") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Button("Check Now") { Task { await About.checkForUpdates() } }
                    .buttonStyle(Chip(selected: true))
                Text("(Version \(HbarCore.version))").font(Theme.note).foregroundStyle(Theme.textMuted)
            }
        } status: { EmptyView() }
    }

    @ViewBuilder private var compilation: some View {
        field("Engine", symbol: "cpu") {
            HStack(spacing: 2) {
                ForEach(Engine.allCases, id: \.self) { engine in
                    Button(engine.rawValue) { model.options.engine = engine }
                        .buttonStyle(Chip(selected: model.options.engine == engine))
                        .accessibilityAddTraits(model.options.engine == engine ? .isSelected : [])
                }
            }
            .padding(2)
            .background(Theme.textDim.opacity(0.2), in: RoundedRectangle(cornerRadius: 7))
        } status: { EmptyView() }
        field("TeX folder", symbol: "folder") {
            TextField("/Library/TeX/texbin", text: $model.options.texBin).modifier(Input())
        } status: { EmptyView() }
        field("Arguments", symbol: "terminal") {
            TextField("-file-line-error", text: $model.options.extraArguments).modifier(Input())
        } status: {
            if let refusal = argumentsRefusal { Text(refusal).font(Theme.note).foregroundStyle(Theme.error) }
        }
        field("Timeout", symbol: "timer") {
            ValueStepper(label: "Timeout", value: $model.options.timeout, range: 1...120, unit: "s")
        } status: { EmptyView() }
    }

    /// Apple Intelligence and Hbar's use of it: the state beside the repair glyph, Hbar's own
    /// switch, the way to the system's switch (settings.md:24; a copy of it would be redundant,
    /// :14), and where the model runs (generative-ai.md:20, 22).
    @ViewBuilder private var intelligence: some View {
        let state = intelligenceState
        Group {
            HStack(alignment: .center, spacing: 12) {
                aiLogo
                // the words change with the logo, on the same curve: the old blur out as the
                // new blur in (blurReplace, macOS 14; a fade under Reduce Motion)
                VStack(alignment: .leading, spacing: 2) {
                    ZStack(alignment: .leading) {
                        Text(state.title).font(Theme.section).id(state.title).transition(textChange)
                    }
                    ZStack(alignment: .leading) {
                        Text(state.detail).font(Theme.note).foregroundStyle(Theme.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                            .id(state.detail).transition(textChange)
                    }
                }
                .animation(reduceMotion ? .easeInOut(duration: 0.2) : Motion.sweep, value: state.title + state.detail)
            }
            // 20 pt down to the options (8 between them): the header reads as its own block
            .padding(.bottom, 12)
            field("Repair", symbol: "bandage") {
                Button { model.usesAI.toggle() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: model.usesAI ? "checkmark.square.fill" : "square")
                        Text("Use Apple Intelligence")
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverText()
                .checkbox("Use Apple Intelligence", isOn: model.usesAI) { model.usesAI.toggle() }
            } status: { EmptyView() }
            field("Setup", symbol: "switch.2") {
                // Apple Intelligence lives in the Siri pane on macOS 27
                Button("Open System Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension")!)
                }
                .buttonStyle(Chip(selected: true))
                // nothing to turn on there on an older macOS or an unsupported Mac
                .disabled(availability == .needsNewerMacOS || availability == .notEligible)
            } status: { EmptyView() }
            field("Privacy", symbol: "hand.raised") {
                Text("Runs locally on this Mac. No servers.").foregroundStyle(Theme.textMuted)
            } status: { EmptyView() }
        }
        // back from System Settings, Hbar becomes active again: the state may have changed
        .onAppear { availability = Repair.availability }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            availability = Repair.availability
        }
    }

    /// The old words blur out quickly, the new ones blur in on the logo's curve just after: run
    /// together, the two overlapped for ~0.3 s and read as a smudge [frame captures].
    private var textChange: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: AnyTransition(.blurReplace).animation(Motion.sweep.delay(0.12)),
                                              removal: AnyTransition(.blurReplace).animation(.easeIn(duration: 0.12)))
    }

    /// The repair glyph, in colour only while Hbar uses Apple Intelligence (like the panel). The
    /// colour grows from the glyph's centre out past its corners behind a soft edge when Repair
    /// is switched on, and shrinks back into the centre when off; under Reduce Motion it fades
    /// instead (accessibility.md:96).
    private var aiLogo: some View {
        let lit = availability == .ready && model.usesAI
        let height = 32.0, width = FMGlyph.width(height: height)
        // the solid 70% of the disc reaches the corners; the outer 30% is the soft edge
        let diameter = 2 * (width * width + height * height).squareRoot() / 2 / 0.7
        return ZStack {
            FMGlyph().fill(Theme.textDim)
            FMGlyph().fill(FMGlyph.gradient)
                .mask {
                    Circle()
                        .fill(RadialGradient(stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                                             center: .center, startRadius: 0, endRadius: diameter / 2))
                        .frame(width: diameter, height: diameter)
                        // not 0: a singular transform; at 0.001 the disc is a hundredth of a point
                        .scaleEffect(lit || reduceMotion ? 1 : 0.001)
                }
                .opacity(reduceMotion && !lit ? 0 : 1)
        }
        .frame(width: width, height: height)
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : Motion.sweep, value: lit)
        .accessibilityHidden(true)
    }

    /// The pane's header: a status word and one line on what to do.
    private var intelligenceState: (title: String, detail: String) {
        let hint = Self.languageMismatch.map { "Siri's language (\($0.siri)) must match the system's (\($0.system))." }
        switch availability {
        case .ready: return model.usesAI ? ("Ready", Repair.modelName.map { "\($0), on this Mac." } ?? "Apple's on-device model, on this Mac.")
            : ("Off in Hbar", "Other apps keep Apple Intelligence.")
        case .needsNewerMacOS: return ("Needs macOS 26", "Apple Intelligence came with macOS 26.")
        case .notEligible: return ("Not on this Mac", "Apple Intelligence needs a supported Mac.")
        case .turnedOff: return ("Turned off", hint ?? "Turn it on in System Settings.")
        case .notReady: return ("Not ready", hint ?? "The model may still be downloading.")
        case .unavailable: return ("Unavailable", hint ?? "See System Settings.")
        }
    }

    /// Siri's language and the system's, by name, when they are different languages: Apple
    /// Intelligence needs them to match (a frequent trap for French Macs with Siri in English).
    /// Read from undocumented preferences, so only a hint; nil when unknown.
    private static var languageMismatch: (siri: String, system: String)? {
        guard let siri = UserDefaults(suiteName: "com.apple.assistant.backedup")?.string(forKey: "Session Language"),
              let system = Locale.preferredLanguages.first,
              let a = Locale(identifier: siri).language.languageCode, let b = Locale(identifier: system).language.languageCode,
              a != b else { return nil }
        let name = { (code: Locale.LanguageCode) in Locale.current.localizedString(forLanguageCode: code.identifier) ?? code.identifier }
        return (name(a), name(b))
    }

    /// Asks first (HIG Alerts: an uncommon action that cannot be undone). Reset is the default
    /// button: the person chose it, as with Empty Trash (alerts.md:42).
    private func confirmReset() {
        guard let window = NSApp.keyWindow else { return }
        let alert = NSAlert()
        alert.messageText = "Reset all settings?"
        alert.informativeText = "Startup, the Dock, the shortcut, compilation, fonts and AI go back to their defaults. Your preamble and background stay."
        alert.addButton(withTitle: "Reset")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [model] response in
            if response == .alertFirstButtonReturn { model.resetSettings() }
        }
    }

    @ViewBuilder private var renderStatus: some View {
        if let error = model.error {
            Text(error).font(Theme.note).foregroundStyle(Theme.error).textSelection(.enabled)
        } else if let last = model.lastRender {
            Text("Last render: \(last)").font(Theme.note).foregroundStyle(Theme.textMuted)
        }
    }

    private var argumentsRefusal: String? {
        do { _ = try model.options.arguments(); return nil } catch { return "\(error)" }
    }

    @ViewBuilder private var fontFields: some View {
        let options = model.options
        let usable = options.engine != .pdflatex
        field("Text font", symbol: "character") {
            HStack {
                FontPicker(title: options.textFont.isEmpty ? "From the preamble" : options.textFont,
                           choices: model.fonts?.text ?? [], allowTyped: true, open: $openPicker, id: "text") { model.chooseTextFont($0) }
                if !options.textFont.isEmpty && openPicker != "text" {
                    Text("Aa Bb 123").font(.custom(options.textFont, size: 15)).foregroundStyle(Theme.textMuted)
                }
            }
            .disabled(!usable || model.fonts == nil)
        } status: {
            if model.fonts == nil {
                Text("Reading the installed fonts...").font(Theme.note).foregroundStyle(Theme.textMuted)
            } else if !usable {
                Text("pdflatex ignores these fonts.").font(Theme.note).foregroundStyle(Theme.textMuted)
            }
        }
        field("Math font", symbol: "function") {
            VStack(alignment: .leading, spacing: 4) {
                Button { model.setSeparateMathFont(!options.separateMathFont) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: options.separateMathFont ? "checkmark.square.fill" : "square")
                        Text("Choose separately")
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hoverText()
                .checkbox("Choose separately", isOn: options.separateMathFont) { model.setSeparateMathFont(!options.separateMathFont) }
                if options.separateMathFont {
                    FontPicker(title: model.fonts?.mathFamily(tex: options.mathFont) ?? (options.mathFont.isEmpty ? "From the preamble" : options.mathFont),
                               choices: model.fonts?.math.map(\.family) ?? [], open: $openPicker, id: "math") { family in
                        model.options.mathFont = family.isEmpty ? "" : model.fonts?.math.first { $0.family == family }?.tex ?? ""
                    }
                }
            }
            .disabled(!usable || model.fonts == nil)
        } status: {
            if !options.separateMathFont && usable && !options.textFont.isEmpty {
                Text(options.mathFont.isEmpty ? "No matching math font, i.e. the preamble decides."
                     : "Matched: \(model.fonts?.mathFamily(tex: options.mathFont) ?? options.mathFont)")
                    .font(Theme.note).foregroundStyle(Theme.textMuted)
            }
        }
    }

    /// The pane's one help button (HIG Buttons > Help buttons: the system's, at most one per
    /// window, lower corner of a settings pane; the right one here), opening what each
    /// setting does.
    // a popover, not a Help Book (Hbar has none); HelpLink(anchor:) once one exists
    private var helpButton: some View {
        HelpLink { showHelp = true }
            .popover(isPresented: $showHelp, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(help, id: \.0) { setting, text in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(setting).font(Theme.section)
                            Text(text).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(16)
                .frame(width: 380, alignment: .leading)
            }
    }

    private var help: [(String, String)] {
        switch pane {
        case .general: [
            ("Startup", "Opens Hbar in the menu bar when you log in."),
            ("Dock", "Off: Hbar lives in the menu bar only. The shortcut and Spotlight still open it."),
            ("Shortcut", "Shows and hides Hbar from any app. Needs ⌘, ⌃ or ⌥."),
            ("Updates", "Checks GitHub when you click. Updates go through Homebrew."),
            ("Reset All", "Every setting back to its default. Your preamble and background stay."),
        ]
        case .compilation: [
            ("Engine", "pdflatex: fastest, no fonts by name.\nlualatex, xelatex: any installed font."),
            ("TeX folder", "Where the engines are. MacTeX: /Library/TeX/texbin."),
            ("Arguments", "Extra TeX options, as -option=value. Shell escape stays off."),
            ("Timeout", "Longer renders are stopped."),
        ]
        case .fonts: [
            ("Text font", "Any installed font. Needs lualatex or xelatex."),
            ("Math font", "Unticked: matches the text font (Libertinus Serif gets Libertinus Math).\nTicked: your pick, among fonts made for maths."),
        ]
        case .intelligence: [
            ("Repair", "Off: Hbar shows no repair. Other apps keep Apple Intelligence."),
            ("Setup", "Apple Intelligence itself is turned on there, for every app."),
            ("Privacy", "The model runs locally, with no server: formulas never leave this Mac."),
        ]
        }
    }

    /// Symbol and label, control, and the status under it (warnings, refusals), which always
    /// shows. Every row has a symbol (HIG Menus: icons for all items in a group, or none).
    /// Every control gets the height of the tallest one (Engine's group), so single-line rows
    /// sit at one pitch whatever their control: a checkbox row was 27 pt apart, a text field's 33.
    private func field(_ label: String, symbol: String, @ViewBuilder control: () -> some View,
                       @ViewBuilder status: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            labelColumn(label, symbol: symbol)
            VStack(alignment: .leading, spacing: 3) {
                // maxWidth too: with a min height alone, Check Now came out truncated
                control().frame(maxWidth: .infinity, minHeight: Self.rowHeight, alignment: .leading)
                status().fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    static let rowHeight = 26.0
    /// Between rows, and from the last row to the help button.
    static let rowSpacing = 12.0

    /// The left column: the symbol in a slot of one width for all, so the labels line up
    /// (widest, function: 21 pt at Body), then the label. The symbol is hidden from VoiceOver:
    /// the label says the same.
    private func labelColumn(_ label: String, symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol).frame(width: 22).accessibilityHidden(true)
            Text(label)
        }
        .foregroundStyle(Theme.text)
        .frame(width: 138, alignment: .leading)
    }
}

extension View {
    /// The hand-drawn checkboxes (a square symbol and a label in a plain button) as VoiceOver
    /// should read them: a checkbox with its state, not a bare button.
    func checkbox(_ title: String, isOn: Bool, toggle: @escaping () -> Void) -> some View {
        accessibilityRepresentation { Toggle(title, isOn: Binding(get: { isOn }, set: { _ in toggle() })) }
    }
}
