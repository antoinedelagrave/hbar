import AppKit
import HbarCore
import SwiftUI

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
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func make() -> NSWindow {
        let tabs = Panes()
        tabs.tabStyle = .toolbar
        for pane in SettingsPane.allCases {
            // the pane reports its own height and fit() sizes the window to it: the tab
            // controller sizes the window only on a pane switch, and the hosting view's own
            // sizing grew the window for an open font list and never shrank it back (nor did
            // a hosting view's intrinsic-size changes fire inside the tab view)
            let host = NSHostingController(rootView: SettingsView(model: model, pane: pane))
            host.sizingOptions = []
            host.title = pane.rawValue // the window title follows the selected pane's
            host.preferredContentSize = host.sizeThatFits(in: NSSize(width: 560, height: 10_000)) // for pane switches
            host.rootView = SettingsView(model: model, pane: pane) { [weak self, weak host] height in
                guard let self, let host else { return }
                host.preferredContentSize.height = height
                self.fit(host)
            }
            let item = NSTabViewItem(viewController: host)
            item.label = pane.rawValue
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
            tabs.addTabViewItem(item)
        }
        tabs.selectedTabViewItemIndex = min(UserDefaults.standard.integer(forKey: Panes.key), SettingsPane.allCases.count - 1)
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        if !window.setFrameUsingName("Settings") { window.center() }
        window.setFrameAutosaveName("Settings")
        return window
    }

    /// The window to the selected pane's height, top edge fixed, in one step.
    private func fit(_ controller: NSViewController) {
        guard let window, let tabs = window.contentViewController as? NSTabViewController,
              tabs.tabViewItems[tabs.selectedTabViewItemIndex].viewController === controller,
              let content = window.contentView else { return }
        let dh = controller.preferredContentSize.height - content.frame.height
        guard abs(dh) >= 0.5 else { return }
        var frame = window.frame
        frame.origin.y -= dh
        frame.size.height += dh
        window.setFrame(frame, display: true)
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

enum SettingsPane: String, CaseIterable {
    case general = "General", compilation = "Compilation", fonts = "Fonts"

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .compilation: "hammer"
        case .fonts: "textformat"
        }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch pane {
            case .general: general
            case .compilation: compilation
            case .fonts: fontFields
            }
            HStack {
                if pane == .general {
                    // no ellipsis: the confirmation asks for no more input (HIG Buttons, Menus)
                    Button("Reset All", action: confirmReset)
                        .buttonStyle(Chip(selected: true))
                        .disabled(model.settingsAreDefault)
                }
                if pane == .compilation { renderStatus }
                Spacer()
                helpButton
            }
        }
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
        field("Startup") {
            Button { model.setOpensAtLogin(!model.opensAtLogin) } label: {
                HStack(spacing: 6) {
                    Image(systemName: model.opensAtLogin ? "checkmark.square.fill" : "square")
                    Text("Open at login")
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textMuted)
            .disabled(!model.isAppBundle)
        } status: {
            if let note = model.loginNote ?? (model.isAppBundle ? nil : "Only for Hbar.app (./make-app.sh builds it)") {
                Text(note).font(Theme.note).foregroundStyle(Theme.textMuted)
            }
        }
        field("Shortcut") {
            ShortcutRecorder(shortcut: model.shortcut, recording: $model.recordingShortcut) { model.shortcut = $0 }
        } status: {
            if model.hotKeyFailed && !model.recordingShortcut {
                Text("\(model.shortcut.label) could not be registered; try another").font(Theme.note).foregroundStyle(Theme.error)
            }
        }
        field("Updates") {
            Button("Check Now") { Task { await About.checkForUpdates() } }
                .buttonStyle(Chip(selected: true))
        } status: {
            Text("Version \(HbarCore.version)").font(Theme.note).foregroundStyle(Theme.textMuted)
        }
    }

    @ViewBuilder private var compilation: some View {
        field("Engine") {
            HStack(spacing: 2) {
                ForEach(Engine.allCases, id: \.self) { engine in
                    Button(engine.rawValue) { model.options.engine = engine }
                        .buttonStyle(Chip(selected: model.options.engine == engine))
                }
            }
            .padding(2)
            .background(Theme.textDim.opacity(0.2), in: RoundedRectangle(cornerRadius: 7))
        } status: { EmptyView() }
        field("TeX folder") {
            TextField("/Library/TeX/texbin", text: $model.options.texBin).modifier(Input())
        } status: { EmptyView() }
        field("Arguments") {
            TextField("-file-line-error", text: $model.options.extraArguments).modifier(Input())
        } status: {
            if let refusal = argumentsRefusal { Text(refusal).font(Theme.note).foregroundStyle(Theme.error) }
        }
        field("Timeout") {
            Stepper("\(Int(model.options.timeout)) s", value: $model.options.timeout, in: 1...120)
        } status: { EmptyView() }
    }

    /// Asks first (HIG Alerts: an uncommon action that cannot be undone). Reset is the default
    /// button: the person chose it, as with Empty Trash (alerts.md:42).
    private func confirmReset() {
        guard let window = NSApp.keyWindow else { return }
        let alert = NSAlert()
        alert.messageText = "Reset all settings?"
        alert.informativeText = "Startup, the shortcut, compilation and fonts go back to their defaults. Your preamble and background stay."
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
        field("Text font") {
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
        field("Math font") {
            VStack(alignment: .leading, spacing: 4) {
                Button { model.setSeparateMathFont(!options.separateMathFont) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: options.separateMathFont ? "checkmark.square.fill" : "square")
                        Text("Choose separately")
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.textMuted)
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
        }
    }

    /// Label, control, and the status under it (warnings, refusals), which always shows.
    private func field(_ label: String, @ViewBuilder control: () -> some View,
                       @ViewBuilder status: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).foregroundStyle(Theme.text)
                .frame(width: 110, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                control()
                status().fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
