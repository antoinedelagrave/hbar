import AppKit
import Carbon.HIToolbox
import HbarCore
import ServiceManagement
import SwiftUI

/// SwiftUI's property wrapper under another name. Since the macOS 27 SDK, `@State` resolves
/// to a macro whose plugin ships with Xcode only, so a Command Line Tools build (the cask on
/// a Mac without Xcode) fails. Back to `@State` once the CLT ship libSwiftUIMacros.
typealias ViewState = State

/// AppKit entry rather than a SwiftUI App: an App needs a Scene, and its placeholder Settings
/// scene opened as a blank window at launch.
@main
enum HbarApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.mainMenu = mainMenu(delegate)
        withExtendedLifetime(delegate) { app.run() } // NSApplication.delegate is weak
    }

    /// Shown while Hbar is the active app (it has a Dock icon); key equivalents also route
    /// through it while the panel has the keys: without it the editors lose ⌘X/⌘C/⌘V/⌘A/⌘Z,
    /// and ⌘, does nothing.
    @MainActor private static func mainMenu(_ delegate: AppDelegate) -> NSMenu {
        let appMenu = NSMenu(title: "Hbar")
        appMenu.addItem(withTitle: "About Hbar", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(AppDelegate.toggleSettings), keyEquivalent: ",").target = delegate
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Hbar", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            .keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Hbar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Toggle Comment", action: #selector(NSTextView.hbarToggleComment(_:)), keyEquivalent: "/")
        let menu = NSMenu()
        for sub in [appMenu, edit] { // slot 0 is the application menu
            let item = NSMenuItem(title: sub.title, action: nil, keyEquivalent: "")
            item.submenu = sub
            menu.addItem(item)
        }
        return menu
    }
}

/// NSStatusItem + a borderless panel rather than MenuBarExtra (no public way to open its window
/// from code, which the global hotkey needs) or NSPopover (it animates every resize with the
/// content already at its final size, so the content slid).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = Model()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private var host: Host<EditorView>!

    func applicationDidFinishLaunching(_: Notification) {
        // a Dock icon as well as the menu bar one; the .app's Info.plist says the same
        NSApp.setActivationPolicy(.regular)
        host = Host(rootView: EditorView(model: model))
        host.onResize = { [weak self] in Task { @MainActor in self?.place() } }
        panel.contentView = backdrop(around: host)
        panel.delegate = self
        panel.level = .statusBar
        // takes keystrokes without activating the app (a status item click is not granted
        // activation), so it must not hide while the app is inactive either
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear // the backdrop draws the rounded background
        // the glass casts its own shadow; the window's on top of it drew a second outline
        // 10 pt below the panel. The fallback material casts none.
        if #available(macOS 26, *) { panel.hasShadow = false } else { panel.hasShadow = true }
        // the background's colour panel (ColourPanel): shown while Hbar is inactive (the panel
        // does not activate it), and it closes ours too when it loses the keys
        let colours = NSColorPanel.shared
        colours.hidesOnDeactivate = false
        colours.delegate = self

        item.button?.image = menuBarIcon()
        item.button?.target = self
        item.button?.action = #selector(toggle)
        model.onHotKey = { [weak self] in self?.toggle() }
        model.registerHotKey()
        model.loadFonts()
        model.indexFonts()
        // the login item records the app's folder, and `brew upgrade` deletes it: registering
        // again moves the record to this copy (checked by moving a registered test app)
        if model.opensAtLogin { model.setOpensAtLogin(true) }
    }

    /// Opening Hbar again (Dock, Spotlight, Finder) while it runs shows the panel.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        if !panel.isVisible { toggle() }
        return false
    }

    /// The bar centres the image box, and the box includes the subscript's depth, which put
    /// i hbar d 1.2 pt above centre (box 15.63 pt, their ink centre 6.64 pt from the top).
    /// Empty space on top centres them instead; 2.35 pt computed, 3.35 measured in the bar.
    private func menuBarIcon() -> NSImage? {
        guard let url = Bundle.module.url(forResource: "MenuBarIcon", withExtension: "pdf"),
              let pdf = NSImage(contentsOf: url) else { return nil }
        let pad = 3.35
        let icon = NSImage(size: NSSize(width: pdf.size.width, height: pdf.size.height + pad))
        icon.lockFocus()
        pdf.draw(in: NSRect(origin: .zero, size: pdf.size))
        icon.unlockFocus()
        icon.isTemplate = true
        icon.accessibilityDescription = "Hbar"
        return icon
    }

    @objc func toggle() {
        if panel.isVisible { hide(); return }
        place()
        panel.makeKeyAndOrderFront(nil)
        // summon then type: put the cursor in the source editor (the first NSTextView)
        panel.makeFirstResponder(firstTextView(in: host))
    }

    /// A shortcut being recorded stops too: its key monitor would swallow every key press,
    /// with the panel gone and the old shortcut let go.
    private func hide() {
        panel.orderOut(nil)
        NSColorPanel.shared.orderOut(nil)
        model.recordingShortcut = false
    }

    /// ⌘, (and the gear): swap editor and settings inside the same panel.
    @objc func toggleSettings() {
        model.showSettings.toggle()
        if !panel.isVisible { toggle() }
    }

    /// Placed like the system's Sound menu (measured on a screenshot): top edge at the menu
    /// bar's bottom; in the screen's right half, right edge 4.5 pt past the item's highlight
    /// capsule, which the system draws 3.5 pt inside a status item's frame, so 1 pt past the
    /// frame; in the left half, the mirror image (assumed, not measured). The top edge stays
    /// fixed, so a taller panel grows downward; no animation. The window is larger than the
    /// glass by `Self.margin` (see backdrop).
    private func place() {
        guard let button = item.button, let bar = button.window, let display = bar.screen ?? NSScreen.main else { return }
        let screen = display.visibleFrame
        let anchor = bar.convertToScreen(button.convert(button.bounds, to: nil))
        let size = host.fittingSize
        let x = anchor.midX > display.frame.midX ? anchor.maxX + 1 - size.width : anchor.minX - 1
        let glass = NSRect(x: min(max(x, screen.minX + 8), screen.maxX - size.width - 8), y: screen.maxY - size.height, width: size.width, height: size.height)
        let m = Self.margin
        panel.setFrame(NSRect(x: glass.minX - m, y: glass.minY - m, width: glass.width + 2 * m, height: glass.height + m), display: true)
        panel.invalidateShadow()
    }

    /// Transparent room around the glass, sides and bottom: the glass draws its own shadow
    /// outside its rounded shape, and a window ending at the glass's edges cut that shadow
    /// into square corners (as key window). At 24 pt the shadow is down to 2% alpha at the
    /// window's edge. None at the top, which meets the bar. Clicks in this margin, shadow
    /// included, go to the window behind, which closes the panel like any click elsewhere.
    private static let margin = 24.0

    /// The panel's background: regular Liquid Glass, as on the system's menu bar extras
    /// (HIG Materials: the regular variant for popovers); before macOS 26, the popover
    /// material. Corners 16 pt, measured on the Sound menu. Inset by `margin` in a
    /// transparent container.
    private func backdrop(around content: NSView) -> NSView {
        let radius = 16.0
        let m = Self.margin
        let container = NSView()
        let backdrop: NSView
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = radius
            glass.contentView = content
            backdrop = glass
        } else {
            let effect = NSVisualEffectView()
            effect.material = .popover
            effect.state = .active
            let side = 2 * radius + 1
            let mask = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
                NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
                return true
            }
            mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
            effect.maskImage = mask
            content.translatesAutoresizingMaskIntoConstraints = false
            effect.addSubview(content)
            NSLayoutConstraint.activate([
                content.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
                content.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
                content.topAnchor.constraint(equalTo: effect.topAnchor),
                content.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
            ])
            backdrop = effect
        }
        // constraints, not autoresizing: the panel starts at zero size, and autoresizing
        // margins recomputed from a 0x0 container put the glass 24 pt off, as wide as the window
        backdrop.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(backdrop)
        NSLayoutConstraint.activate([
            backdrop.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: m),
            backdrop.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -m),
            backdrop.topAnchor.constraint(equalTo: container.topAnchor),
            backdrop.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -m),
        ])
        return container
    }

    func windowDidResignKey(_: Notification) {
        // like a popover: a click elsewhere closes it. The colour panel is not elsewhere;
        // the next key window is only known after this call
        DispatchQueue.main.async { [self] in
            if !panel.isKeyWindow && !NSColorPanel.shared.isKeyWindow { hide() }
        }
    }

    private func firstTextView(in view: NSView) -> NSTextView? {
        if let tv = view as? NSTextView { return tv }
        return view.subviews.lazy.compactMap(firstTextView).first
    }
}

/// Borderless windows refuse key status by default; the editors need it.
final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// Reports SwiftUI ideal-size changes (preamble shown, error line) so the panel can re-fit.
final class Host<Content: View>: NSHostingView<Content> {
    var onResize: () -> Void = {}
    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        onResize()
    }
}

@MainActor @Observable
final class Model {
    var source = ""
    var mode = Mode.display
    var fontSize = 36.0
    /// The preamble in the editor. Saved as the user's own unless it came from a reopened PDF.
    var preamble = Model.savedPreamble {
        didSet { if !preambleIsForeign { UserDefaults.standard.set(preamble, forKey: "preamble") } }
    }
    /// The preamble is someone else's (a reopened PDF): shown and compiled, never saved over
    /// the user's own, even after edits, until "Use mine".
    var preambleIsForeign = false
    /// The page behind every equation: transparent, or `backgroundColour`. Both kept across
    /// launches; reopening an equation leaves them alone (Equation.background says why).
    var backgroundIsColour = UserDefaults.standard.bool(forKey: "backgroundIsColour") {
        didSet { UserDefaults.standard.set(backgroundIsColour, forKey: "backgroundIsColour") }
    }
    var backgroundColour = UserDefaults.standard.data(forKey: "backgroundColour")
        .flatMap { try? JSONDecoder().decode(RGB.self, from: $0) } ?? .white {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(backgroundColour), forKey: "backgroundColour") }
    }
    var pdf: Data?
    var error: String?
    /// RegisterEventHotKey refused the shortcut; the status item still opens the panel.
    var hotKeyFailed = false
    /// The global shortcut that shows and hides the panel; saved, and registered again on change.
    var shortcut = UserDefaults.standard.data(forKey: "shortcut")
        .flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut")
            if !recordingShortcut { registerHotKey() }
        }
    }
    /// A new shortcut is being typed in the settings: the current one is let go meanwhile, or
    /// pressing it again would close the panel instead of being recorded.
    var recordingShortcut = false {
        didSet {
            guard recordingShortcut != oldValue else { return }
            if recordingShortcut { hotKey?.unregister(); hotKey = nil } else { registerHotKey() }
        }
    }
    @ObservationIgnored private var hotKey: HotKey?
    /// What the shortcut does (the app delegate's toggle).
    @ObservationIgnored var onHotKey: () -> Void = {}

    func registerHotKey() {
        hotKey?.unregister()
        hotKey = HotKey(shortcut) { [weak self] in self?.onHotKey() }
        hotKeyFailed = hotKey == nil
    }

    /// Login items need an app bundle: Hbar.app, not `swift run`.
    let isAppBundle = Bundle.main.bundleIdentifier != nil
    var opensAtLogin = SMAppService.mainApp.status == .enabled
    /// Why the login switch did not take, for the settings view.
    var loginNote: String?

    func setOpensAtLogin(_ on: Bool) {
        let service = SMAppService.mainApp
        do {
            if on { try service.register() } else { try service.unregister() }
            loginNote = service.status == .requiresApproval ? "Allow Hbar in System Settings > General > Login Items" : nil
        } catch {
            loginNote = error.localizedDescription
        }
        opensAtLogin = service.status == .enabled
    }
    var showSettings = false
    var options = UserDefaults.standard.data(forKey: "compileOptions")
        .flatMap { try? JSONDecoder().decode(CompileOptions.self, from: $0) } ?? CompileOptions() {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(options), forKey: "compileOptions")
            if options.texBin != oldValue.texBin { loadFonts(after: .milliseconds(500)) } // the math list comes from it
            if options.engine != oldValue.engine || options.texBin != oldValue.texBin { indexFonts() }
        }
    }

    /// lualatex's font index, built in the background before the first render needs it (the
    /// first build on a fresh TeX Live takes ~15-35 s; HbarCore.indexFonts says why).
    func indexFonts() {
        guard options.engine == .lualatex else { return }
        let texBin = options.texBin
        Task.detached { try? HbarCore.indexFonts(texBin: texBin) } // a failure shows on the render
    }
    /// "lualatex, 0.58 s" after a successful render, for the settings view.
    var lastRender: String?
    /// Read in the background, at launch and when the TeX folder changes; nil until the first read.
    var fonts: FontCatalog?
    private var fontLoad: Task<Void, Never>?

    /// The delay lets the TeX folder be typed without a rescan per keystroke.
    func loadFonts(after delay: Duration = .zero) {
        fontLoad?.cancel()
        let texBin = options.texBin
        fontLoad = Task {
            guard (try? await Task.sleep(for: delay)) != nil else { return }
            let catalog = await Task.detached { FontCatalog.load(texBin: texBin) }.value
            if !Task.isCancelled { fonts = catalog }
        }
    }

    /// Text font; unless the math font is chosen separately, the math font follows it (the
    /// matching math family, or the preamble's when there is none).
    func chooseTextFont(_ family: String) {
        options.textFont = family
        if !options.separateMathFont { options.mathFont = matchedMathFont }
    }

    func setSeparateMathFont(_ on: Bool) {
        options.separateMathFont = on
        if !on { options.mathFont = matchedMathFont }
    }

    var matchedMathFont: String {
        guard let fonts, let family = CompileOptions.mathPartner(of: options.textFont, among: fonts.math.map(\.family))
        else { return "" }
        return fonts.math.first { $0.family == family }!.tex
    }

    var equation: Equation {
        Equation(source: source, preamble: preamble, mode: mode, fontSize: fontSize, background: backgroundIsColour ? backgroundColour : nil)
    }

    /// What a render depends on: changing either re-renders. pdflatex cannot take fonts by
    /// name, so the app leaves them out there (the settings say so) rather than failing.
    struct Job: Equatable { let equation: Equation; let options: CompileOptions }
    var job: Job {
        var o = options
        if o.engine == .pdflatex { (o.textFont, o.mathFont) = ("", "") }
        o.separateMathFont = false // UI state: toggling it alone must not re-render
        return Job(equation: equation, options: o)
    }

    /// Called from .task(id: job): SwiftUI cancels it when the job changes, which is the debounce.
    func render(_ job: Job) async {
        guard !job.equation.source.allSatisfy(\.isWhitespace) else { pdf = nil; error = nil; return }
        guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
        let start = Date()
        let result = await Task.detached { Result { try HbarCore.render(job.equation, options: job.options) } }.value
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let data):
            pdf = data; error = nil
            lastRender = "\(job.options.engine.rawValue), " + String(format: "%.2f s", Date().timeIntervalSince(start))
        case .failure(let e): error = "\(e)"
        }
    }

    func copy() {
        guard let pdf else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(pdf, forType: .pdf)
    }

    /// Reopen an equation from a PDF (pasted from Keynote, dropped from Finder). `load` and the
    /// scan run off the main thread: the data is untrusted and can be large.
    func open(_ load: @escaping @Sendable () -> Data?) async {
        let eq = await Task.detached { load().flatMap { LaTeXiT.equation(inPDF: $0) } }.value
        guard let eq else {
            // for 5 s, then whatever showed before (a render error stays valid: no render ran)
            let (message, before) = ("no equation found in that PDF", error)
            error = message
            try? await Task.sleep(for: .seconds(5))
            if error == message { error = before }
            return
        }
        if eq.preamble != preamble {
            // before the assignment, so its didSet does not save it
            preambleIsForeign = eq.preamble != Model.savedPreamble
            preamble = eq.preamble
        }
        (source, mode, fontSize) = (eq.source, eq.mode, eq.fontSize)
    }

    /// Back to the user's saved preamble after a reopened one.
    func useOwnPreamble() {
        preambleIsForeign = false
        preamble = Model.savedPreamble
    }

    private static var savedPreamble: String { UserDefaults.standard.string(forKey: "preamble") ?? Equation.defaultPreamble }

    /// A dropped file's bytes: local files only (a web URL would be a blocking download), at
    /// most 64 MB.
    nonisolated static func readDropped(_ url: URL) -> Data? {
        guard url.isFileURL, let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 64 << 20
        else { return nil }
        return try? Data(contentsOf: url)
    }

    /// A file to drag out: Keynote and Finder take a PDF file more reliably than raw data.
    func dragItem() -> NSItemProvider {
        guard let pdf else { return NSItemProvider() }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("equation.pdf")
        try? pdf.write(to: url)
        return NSItemProvider(contentsOf: url) ?? NSItemProvider()
    }
}

struct EditorView: View {
    @Bindable var model: Model
    @ViewState private var showPreamble = false
    /// Which font list is open ("text", "math"), so only one is and Esc closes it.
    @ViewState private var openPicker: String?
    /// Settings whose "?" help is expanded.
    @ViewState private var shownHelp: Set<String> = []
    /// Box heights, dragged by their grips and remembered.
    @AppStorage("sourceHeight") private var sourceHeight = 150.0
    @AppStorage("previewHeight") private var previewHeight = 170.0
    @AppStorage("preambleHeight") private var preambleHeight = 180.0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if model.showSettings { settings } else { editor }
        }
        .padding(12)
        .frame(width: 560)
        .font(Theme.ui)
        .foregroundStyle(Theme.text)
        // no animations (outermost): the panel resizes in one step, and
        // an animated layout inside it slid, and left stale lines in the preamble's NSTextView
        .transaction { $0.animation = nil }
        .task(id: model.job) { await model.render(model.job) }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, url.isFileURL else { return false }
            Task { await model.open { Model.readDropped(url) } }
            return true
        }
    }

    /// The hint says what the mode does, so the four buttons are not cryptic; the example sits
    /// on its own line so wrapping never splits it.
    private var modeHint: String {
        switch model.mode {
        case .display: "Display: an equation on its own line,\nfull-size fractions, limits above and below\n\\sum_n \\frac{1}{n^2}"
        case .inline: "Inline: maths inside a sentence,\nsmall fractions, limits on the side\n\\sum_n \\frac{1}{n^2}"
        case .text: "Text: words, with $...$ around the maths\nThe energy is $E = mc^2$."
        case .align: "Align: several lines, split by \\\\ and aligned at &\na &= b \\\\ c &= d"
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            CodeEditor(text: $model.source)
                .overlay { if model.source.isEmpty { hint(modeHint) } }
                .card()
                .frame(height: sourceHeight)
                .overlay(alignment: .bottom) { ResizeGrip(height: $sourceHeight) }
            HStack {
                HStack(spacing: 2) {
                    ForEach(Mode.allCases, id: \.self) { mode in
                        Button(String(describing: mode)) { model.mode = mode }
                            .buttonStyle(Chip(selected: model.mode == mode))
                    }
                }
                .padding(2)
                .background(Theme.textDim.opacity(0.2), in: RoundedRectangle(cornerRadius: 7))
                Spacer()
                backgroundPicker
                Stepper("\(Int(model.fontSize)) pt", value: $model.fontSize, in: 6...144, step: 2)
                    .foregroundStyle(Theme.textMuted)
            }
            preview
            if let error = model.error ?? (model.hotKeyFailed ? "\(model.shortcut.label) could not be registered. Open Hbar from the menu bar icon" : nil) {
                Text(error)
                    .font(Theme.note)
                    .foregroundStyle(Theme.error)
                    .textSelection(.enabled)
            }
            // the whole row toggles, not only the chevron
            Button { showPreamble.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right")
                        .imageScale(.small)
                        .rotationEffect(.degrees(showPreamble ? 90 : 0))
                    Text("Preamble")
                    Spacer()
                }
                .foregroundStyle(Theme.textMuted)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if model.preambleIsForeign {
                HStack {
                    Text("Preamble from the reopened equation, not saved as yours")
                        .font(Theme.note).foregroundStyle(Theme.textMuted)
                    Spacer()
                    Button("Use mine", action: model.useOwnPreamble).buttonStyle(Chip(selected: true))
                }
            }
            if showPreamble {
                CodeEditor(text: $model.preamble)
                    .card()
                    .frame(height: preambleHeight)
                    .overlay(alignment: .bottom) { ResizeGrip(height: $preambleHeight) }
            }
            HStack {
                Button("Copy PDF", action: model.copy)
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                    .disabled(model.pdf == nil)
                Button("Open from Clipboard") {
                    let data = NSPasteboard.general.data(forType: .pdf)
                    Task { await model.open { data } }
                }
                Spacer()
                Button { model.showSettings = true } label: { Image(systemName: "gearshape") }
                    .help("Compilation settings (⌘,)")
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(Chip(selected: true))
        }
    }

    private static let engineHelp: [Engine: String] = [
        .pdflatex: "pdflatex: fastest. Classic TeX fonts and Type 1 font packages (libertinus, newtx); cannot use fonts by name.",
        .lualatex: "lualatex: OpenType and system fonts through fontspec and unicode-math.",
        .xelatex: "xelatex: OpenType and system fonts through fontspec and unicode-math.",
    ]

    private var settings: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Settings").foregroundStyle(Theme.textMuted)
                Spacer()
                Button("Done") { model.showSettings = false }
                    .buttonStyle(Chip(selected: true))
                    // while a font list is open, Esc closes the list, not the settings
                    .keyboardShortcut(openPicker == nil ? .cancelAction : nil)
            }
            section("General")
            field("Startup", help: "Starts Hbar in the menu bar when you log in.") {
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
            field("Shortcut", help: "Shows and hides Hbar from any app. Click, then press the new keys, with at least one of ⌘ ⌃ ⌥; Esc cancels.") {
                ShortcutRecorder(shortcut: model.shortcut, recording: $model.recordingShortcut) { model.shortcut = $0 }
            } status: {
                if model.hotKeyFailed && !model.recordingShortcut {
                    Text("\(model.shortcut.label) could not be registered; try another").font(Theme.note).foregroundStyle(Theme.error)
                }
            }
            section("Compilation")
            field("Engine", help: Self.engineHelp[model.options.engine]) {
                HStack(spacing: 2) {
                    ForEach(Engine.allCases, id: \.self) { engine in
                        Button(engine.rawValue) { model.options.engine = engine }
                            .buttonStyle(Chip(selected: model.options.engine == engine))
                    }
                }
                .padding(2)
                .background(Theme.textDim.opacity(0.2), in: RoundedRectangle(cornerRadius: 7))
            } status: { EmptyView() }
            field("TeX folder", help: "Where the engines live. MacTeX installs them in /Library/TeX/texbin.") {
                TextField("/Library/TeX/texbin", text: $model.options.texBin).modifier(Input())
            } status: { EmptyView() }
            field("Arguments", help: "Extra options for TeX, e.g. -file-line-error. Placed before Hbar's own flags, which always win, so shell escape stays off. Values as -option=value.") {
                TextField("-file-line-error", text: $model.options.extraArguments).modifier(Input())
            } status: {
                if let refusal = argumentsRefusal { Text(refusal).font(Theme.note).foregroundStyle(Theme.error) }
            }
            field("Timeout", help: "A render that takes longer is stopped.") {
                Stepper("\(Int(model.options.timeout)) s", value: $model.options.timeout, in: 1...120)
            } status: { EmptyView() }
            section("Fonts")
            fontFields
            HStack(alignment: .top) {
                if let error = model.error {
                    Text(error).font(Theme.note).foregroundStyle(Theme.error).textSelection(.enabled)
                } else if let last = model.lastRender {
                    Text("Last render: \(last)").font(Theme.note).foregroundStyle(Theme.textMuted)
                }
                Spacer()
                Button("Reset") { model.options = CompileOptions() }
                    .buttonStyle(Chip(selected: true))
                    .disabled(model.options == CompileOptions())
            }
        }
    }

    private var argumentsRefusal: String? {
        do { _ = try model.options.arguments(); return nil } catch { return "\(error)" }
    }

    @ViewBuilder private var fontFields: some View {
        let options = model.options
        let usable = options.engine != .pdflatex
        field("Text font", help: "Any font installed on this Mac, by family name. Needs lualatex or xelatex. \"From the preamble\" adds nothing.") {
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
        field("Math font", help: "Off: the math font follows the text font when a matching one exists, otherwise the preamble decides. On: pick it yourself. Only fonts with an OpenType MATH table can typeset maths, so only those are listed.") {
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

    /// Section title with a hairline: groups the settings without boxes.
    private func section(_ title: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(Theme.section)
            Rectangle().fill(Theme.border).frame(height: 0.5)
        }
        .padding(.top, 6)
    }

    /// Label with a "?" that reveals the help; the status (warnings, refusals) always shows.
    private func field(_ label: String, help: String?, @ViewBuilder control: () -> some View,
                       @ViewBuilder status: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            HStack(spacing: 4) {
                Text(label).foregroundStyle(Theme.textMuted)
                if help != nil {
                    Button { shownHelp.formSymmetricDifference([label]) } label: {
                        Image(systemName: shownHelp.contains(label) ? "questionmark.circle.fill" : "questionmark.circle")
                            .foregroundStyle(Theme.textMuted)
                    }
                    .buttonStyle(.plain)
                    .help("What is this?")
                }
            }
            .frame(width: 110, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                control()
                status().fixedSize(horizontal: false, vertical: true)
                if let help, shownHelp.contains(label) {
                    Text(help).font(Theme.hint).foregroundStyle(Theme.textMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Transparent, or a colour shown as a swatch; the colour chip opens the system colour panel.
    private var backgroundPicker: some View {
        HStack(spacing: 2) {
            Button("transparent") {
                model.backgroundIsColour = false
                NSColorPanel.shared.orderOut(nil)
            }
            .buttonStyle(Chip(selected: !model.backgroundIsColour))
            Button {
                model.backgroundIsColour = true
                ColourPanel.shared.show(model.backgroundColour) { [model] in model.backgroundColour = $0 }
            } label: {
                HStack(spacing: 6) {
                    Text("colour")
                    let c = model.backgroundColour
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(.sRGB, red: c.red, green: c.green, blue: c.blue))
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.textDim, lineWidth: 0.5)) // white on the card
                        .frame(width: 11, height: 11)
                }
            }
            .buttonStyle(Chip(selected: model.backgroundIsColour))
            .help("Click to choose the colour")
        }
        .padding(2)
        .background(Theme.textDim.opacity(0.2), in: RoundedRectangle(cornerRadius: 7))
    }

    private var preview: some View {
        // dark mode: a transparent page's ink drawn light on the dark card, colours kept on their
        // hue (HIG Dark Mode > Icons and images: adapt an asset that suits only one mode). On
        // screen only: the copied and dragged PDF keep their colours. A coloured page shows as is.
        let lightInk = scheme == .dark && !model.backgroundIsColour
        return ZStack {
            Color.clear.cardBackground(radius: 6)
            if let pdf = model.pdf, let image = NSImage(data: pdf) {
                let equation = Image(nsImage: image).resizable().scaledToFit()
                Group {
                    if lightInk { equation.colorInvert().hueRotation(.degrees(180)) } else { equation }
                }
                .padding(8)
                .onDrag { model.dragItem() }
            } else {
                hint("The equation appears here. Drag it into your slides")
            }
        }
        .frame(height: previewHeight)
        .overlay(alignment: .bottom) { ResizeGrip(height: $previewHeight) }
    }

    private func hint(_ s: String) -> some View {
        Text(s).font(Theme.hint).foregroundStyle(Theme.placeholder)
            .multilineTextAlignment(.center).padding(.horizontal, 16).allowsHitTesting(false)
    }
}

private extension View {
    /// Editor on the theme's card colour.
    func card() -> some View {
        padding(4).cardBackground(radius: 6)
    }
}

/// A one-line text field in the theme: card background.
struct Input: ViewModifier {
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .cardBackground(radius: 5)
    }
}

/// Buttons in the theme's font: native ones ignore SwiftUI's font. Selected = card, else flat.
struct Chip: ButtonStyle {
    let selected: Bool
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, selected: selected) }

    private struct Label: View {
        let configuration: ButtonStyleConfiguration
        let selected: Bool
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .foregroundStyle(selected ? Theme.text : Theme.textMuted)
                .background { if selected { Color.clear.cardBackground(radius: 5) } }
                .opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
                .contentShape(Rectangle())
        }
    }
}
