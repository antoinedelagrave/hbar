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
        appMenu.addItem(withTitle: "About Hbar", action: #selector(AppDelegate.showAbout), keyEquivalent: "").target = delegate
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(AppDelegate.showSettings), keyEquivalent: ",").target = delegate
        appMenu.addItem(withTitle: "Check for Updates…", action: #selector(AppDelegate.checkForUpdates), keyEquivalent: "").target = delegate
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Hbar", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            .keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Hbar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        // HIG the-menu-bar.md:52, 115: Close lives in the File menu. Closes Settings, and the
        // panel through Panel.performClose (NSWindow would disable it for a borderless window)
        let file = NSMenu(title: "File")
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Toggle Comment", action: #selector(NSTextView.hbarToggleComment(_:)), keyEquivalent: "/")
        let menu = NSMenu()
        for sub in [appMenu, file, edit] { // slot 0 is the application menu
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
    private lazy var settings: SettingsWindow = {
        let s = SettingsWindow(model: model)
        s.onClose = { [weak self] in self?.settingsClosed() }
        // a pinned panel (.statusBar) would cover the settings: normal level while they are in use
        s.onFront = { [weak self] front in self?.panel.level = front ? .normal : .statusBar }
        s.avoid = { [weak self] in
            guard let self, panel.isVisible else { return nil }
            return panel.frame.insetBy(dx: Self.margin, dy: 0) // the glass, not its shadow's margin
        }
        return s
    }()

    func applicationDidFinishLaunching(_: Notification) {
        // a Dock icon as well as the menu bar one, unless turned off in General
        model.applyDockPolicy()
        host = Host(rootView: EditorView(model: model))
        host.onResize = { [weak self] in Task { @MainActor in self?.place() } }
        panel.contentView = backdrop(around: host)
        panel.delegate = self
        // closed on purpose (icon, shortcut, ⌘W, Esc), pinned or not
        panel.onClose = { [weak self] in self?.hide() }
        // Esc stops a repair, then closes the error box, then the panel (HIG keyboards.md:28:
        // Esc cancels the current action)
        panel.dismissFirst = { [weak self] in
            guard let self else { return false }
            if model.repairing { model.cancelRepair(); return true }
            guard model.boxAnchor != nil else { return false }
            model.closeBox()
            return true
        }
        // a click outside the box and its token closes it, and goes on to what it hit
        panel.onMouseDown = { [weak self] event in
            guard let self, let anchor = model.boxAnchor else { return }
            let screen = panel.convertPoint(toScreen: event.locationInWindow)
            if anchor.contains(screen) || model.boxView.screenFrame?.contains(screen) == true { return }
            model.closeBox()
        }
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
        item.button?.action = #selector(iconClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        // VoiceOver has no Show Menu on the button, whose menu is set only during a click
        item.button?.setAccessibilityCustomActions([
            NSAccessibilityCustomAction(name: "Show Menu") { [weak self] in
                MainActor.assumeIsolated { self?.showIconMenu() }
                return true
            },
        ])
        model.onHotKey = { [weak self] in self?.toggle() }
        model.onOpenSettings = { [weak self] in self?.showSettings() }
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
        if panel.isVisible { hide() } else { show() }
    }

    /// A click opens the panel; a secondary click or Control-click the app's commands (HIG
    /// pointing-devices.md:63), which the App menu holds too but shows only with a Dock icon.
    @objc private func iconClicked() {
        // currentEvent stays the app's last event: an accessibility press after a right-click
        // in an editor would read it, so only an event in the icon's own window counts
        let event = NSApp.currentEvent.flatMap { $0.window === item.button?.window ? $0 : nil }
        guard event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true else { return toggle() }
        showIconMenu()
    }

    private func showIconMenu() {
        // performClick tracks the menu and returns; should it send the action instead, this
        // stops the recursion
        guard item.menu == nil else { return }
        item.menu = iconMenu // the system pops it under the icon, highlighted
        item.button?.performClick(nil)
        item.menu = nil // else every click opens it
    }

    /// No key equivalents shown (HIG context-menus.md:19); about three groups (:20).
    private lazy var iconMenu: NSMenu = {
        let menu = NSMenu()
        menu.addItem(withTitle: "About Hbar", action: #selector(showAbout), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Hbar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        return menu
    }()

    private func show() {
        // every opening unfolds from the top row (chosen over motion.md:16)
        place(unfoldFrom: Self.foldedHeight)
        panel.makeKeyAndOrderFront(nil)
        // summon then type: put the cursor in the source editor (the preamble's may sit above it)
        panel.makeFirstResponder(sourceTextView(in: host))
    }

    private func hide() {
        model.closeBox()
        panel.orderOut(nil)
        NSColorPanel.shared.orderOut(nil)
    }

    /// ⌘, the App menu, the icon's menu and the gear. The panel stays open while the settings
    /// are, whichever window has the keys, so a change shows in it at once (the editors'
    /// colours); the settings open beside it (SettingsWindow.avoid).
    @objc func showSettings() {
        settings.show()
    }
    /// Back to the panel, if it is open: a click elsewhere then closes it, as before.
    private func settingsClosed() {
        if panel.isVisible { panel.makeKeyAndOrderFront(nil) }
    }

    @objc func showAbout() { About.show() }
    @objc func checkForUpdates() { Task { await About.checkForUpdates() } }

    /// In the top-right corner of the screen that shows the menu bar icon, top edge at the menu
    /// bar's bottom, wherever the icon is: the system moves and hides menu bar extras
    /// (the-menu-bar.md:175), and a panel hanging under an icon near the middle (a notched
    /// display's crowded bar) covered the middle of the screen, where the slide to drop the
    /// equation on is (popovers.md:10). The top edge stays fixed, so a taller panel grows
    /// downward. The window is larger than the glass by `Self.margin` (see backdrop).
    ///
    /// Unfolding (every opening, preamble shown or hidden): the window takes the taller of the
    /// two heights at once, and only the glass's height animates, so its edge slides over the
    /// content (popovers.md:17; an animated NSTextView height left stale lines). Any other
    /// change (grips, error line) is one step.
    private func place(unfoldFrom start: Double? = nil) {
        guard let button = item.button, let bar = button.window, let display = bar.screen ?? NSScreen.main else { return }
        let preambleToggled = model.showPreamble != placedPreamble
        placedPreamble = model.showPreamble
        if unfolding { return } // the animation's end places again
        let screen = display.visibleFrame
        // not fittingSize: it would read back hostHeight
        let size = host.intrinsicContentSize
        let from = start ?? glassHeight.constant
        let animate = (start != nil || preambleToggled) && abs(size.height - from) > 0.5
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let tall = animate ? max(from, size.height) : size.height
        // fixed and large: a size change reaching SwiftUI mid-animation threw the content off
        // (old layout centred in the new height for ~0.1 s); the clipping view crops it
        hostHeight.constant = max(display.frame.height, size.height)
        glassHeight.constant = animate ? from : size.height
        let glass = NSRect(x: screen.maxX - size.width - Self.edge, y: screen.maxY - tall, width: size.width, height: tall)
        let m = Self.margin
        panel.setFrame(NSRect(x: glass.minX - m, y: glass.minY - m, width: glass.width + 2 * m, height: glass.height + m), display: true)
        panel.invalidateShadow()
        guard animate else { return }
        unfolding = true
        panel.contentView?.layoutSubtreeIfNeeded()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.unfoldDuration
            let c = Motion.curve.map(Float.init)
            context.timingFunction = CAMediaTimingFunction(controlPoints: c[0], c[1], c[2], c[3])
            glassHeight.animator().constant = size.height
        } completionHandler: { [weak self] in
            Task { @MainActor in
                self?.unfolding = false
                self?.place() // the final height, window included
            }
        }
    }
    private var glassHeight: NSLayoutConstraint!
    private var hostHeight: NSLayoutConstraint!
    private var unfolding = false
    private var placedPreamble = false
    /// The glass's height when an opening starts: the top row (24 pt) and the glass's inset.
    private static let foldedHeight = 24 + 2 * EditorView.inset

    /// The glass's right edge from the screen's: on a 1512 pt MacBook display it meets the
    /// clock's left edge (clock at x 1378-1492, measured), clear of the corner. A fixed distance,
    /// not the clock's frame: another clock format or screen gives another landmark.
    private static let edge = 134.0

    /// Transparent room around the glass, sides and bottom: the glass draws its own shadow
    /// outside its rounded shape, and a window ending at the glass's edges cut that shadow
    /// into square corners (as key window). At 24 pt the shadow is down to 2% alpha at the
    /// window's edge. None at the top, which meets the bar. Clicks in this margin, shadow
    /// included, go to the window behind, which closes the panel like any click elsewhere.
    private static let margin = 24.0

    /// The panel's background: regular Liquid Glass, as on the system's menu bar extras
    /// (HIG Materials: the regular variant for popovers); before macOS 26, the popover
    /// material. Corners 16 pt, measured on the Sound menu. Inset by `margin` in a
    /// transparent container. The content hangs from the top of a clipping view, taller than
    /// the glass (place): the glass can be shorter while it unfolds.
    private func backdrop(around host: NSView) -> NSView {
        let radius = 16.0
        let m = Self.margin
        let container = NSView()
        let content = NSView()
        content.clipsToBounds = true
        host.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(host)
        hostHeight = host.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            host.topAnchor.constraint(equalTo: content.topAnchor),
            hostHeight,
        ])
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
        glassHeight = backdrop.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            backdrop.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: m),
            backdrop.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -m),
            backdrop.topAnchor.constraint(equalTo: container.topAnchor),
            glassHeight,
        ])
        return container
    }

    func windowDidResignKey(_: Notification) {
        // pinned: stays open over the other windows (its level is .statusBar) until unpinned
        // or closed from the icon, the shortcut, ⌘W or Esc; the settings open: stays, to show
        // what they change (applicationDidResignActive closes it when another app is used)
        if model.pinned || settings.isOpen { return }
        // like a popover: a click elsewhere closes it. The colour panel and the settings are
        // not elsewhere; the next key window is only known after this call
        DispatchQueue.main.async { [self] in
            if !panel.isKeyWindow && !NSColorPanel.shared.isKeyWindow && !settings.isOpen { hide() }
        }
    }

    /// Another app is in use: the settings no longer hold the unpinned panel open (above),
    /// or it would float over that app, deaf to clicks elsewhere.
    func applicationDidResignActive(_: Notification) {
        if !model.pinned && settings.isOpen && !model.leavingDock { hide() }
    }

    private func sourceTextView(in view: NSView) -> NSTextView? {
        if let tv = view as? NSTextView, tv.identifier == .source { return tv }
        return view.subviews.lazy.compactMap(sourceTextView).first
    }
}

extension NSUserInterfaceItemIdentifier {
    static let source = Self("source")
}

/// Borderless windows refuse key status by default; the editors need it.
final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }

    /// ⌘W (File > Close) and Esc close the panel (HIG Keyboards: Command-W, Esc).
    var onClose: () -> Void = {}
    /// Esc closes something smaller first (the error box): true when it did.
    var dismissFirst: () -> Bool = { false }
    /// Every click, before the view under it gets it (the error box closes on one outside it).
    var onMouseDown: (NSEvent) -> Void = { _ in }
    override func performClose(_: Any?) { onClose() }
    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action == #selector(performClose(_:)) || super.validateMenuItem(item)
    }

    /// Esc is taken here, before the editors: an NSTextView spends it on word completion
    /// (⌥Esc still completes). Not while an input method is composing, which cancels with it.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown { onMouseDown(event) }
        let editor = firstResponder as? NSTextView
        if event.type == .keyDown, Int(event.keyCode) == kVK_Escape,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function]).isEmpty,
           !(editor?.hasMarkedText() ?? false) {
            if !dismissFirst() { onClose() }
            return
        }
        super.sendEvent(event)
    }
}

extension NSWindow {
    /// A click outside the text field being edited ends the editing: the typed value applies
    /// and the caret goes. AppKit leaves both in place when the click lands on something that
    /// takes no focus (the background, a plain button). The editors are text views, not
    /// fields, and keep their caret as before. A click in a list (scroll view) leaves the field
    /// alone: the font search's results scroll under it, and its ↑↓, Return and Esc need the keys.
    func endEditingOnClickOutside(_ event: NSEvent) {
        guard event.type == .leftMouseDown, let editor = firstResponder as? NSTextView, editor.isFieldEditor,
              let field = editor.delegate as? NSView else { return }
        // the frame view has no superview: it hit-tests in window coordinates
        if let hit = contentView?.superview?.hitTest(event.locationInWindow),
           hit.isDescendant(of: field) || hit.enclosingScrollView != nil { return }
        makeFirstResponder(nil)
    }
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
    var source = "" {
        // typing over a repair keeps it: only Revert brings the old source back
        didSet { if let repair, source != repair.fixed { self.repair = nil } }
    }
    var mode = Mode.display
    /// The size of new equations, a setting (Settings > Fonts).
    var fontSize = (UserDefaults.standard.object(forKey: "fontSize") as? Double).flatMap { $0.isFinite ? min(max($0, 6), 144) : nil } ?? Model.defaultFontSize {
        didSet {
            // the size field writes back on every commit, focus loss included: an unchanged
            // value must not drop a reopened equation's size
            guard fontSize != oldValue else { return }
            UserDefaults.standard.set(fontSize, forKey: "fontSize")
            reopenedSize = nil // a chosen size applies at once, to the open equation too
        }
    }
    static let defaultFontSize = 36.0
    /// A reopened equation's own size, kept while it is open so it matches its slide; the
    /// setting stays as it was.
    var reopenedSize: Double?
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
    /// What the drag and Copy hand over, kept across launches.
    var format = ExportFormat(rawValue: UserDefaults.standard.string(forKey: "exportFormat") ?? "") ?? .pdf {
        didSet { UserDefaults.standard.set(format.rawValue, forKey: "exportFormat") }
    }
    var pdf: Data?
    /// The equation `pdf` was rendered from: the PNG's tag is written from it.
    @ObservationIgnored private var pdfEquation: Equation?
    var error: String?
    /// Where TeX stopped in the source that failed, for the editor to tint.
    var errorSpan: EditorSpan?
    /// The failed render's `TeXError.undefined`, read with `error` only.
    var errorUndefined: (name: String, macro: String?)?
    /// What the repair chip would work on: the render that failed (when a rule or the model
    /// can try), or references that printed ??; nil hides the chip.
    var repairable: (job: Job, problem: Problem)?
    enum Problem { case error(TeXError), unresolved([String]) }
    /// A repair is being asked for (`startRepair`); a new job, Esc or closing the box cancels it.
    var repairing = false
    private var repairTask: (job: Job, task: Task<Void, Never>)?
    /// The rules are looking for the shown error's Fix (render): the box offers no repair until
    /// they answer, so the chip is not replaced by a Fix a moment later.
    var checkingRules = false
    /// Apple Intelligence could run at the last render: without it, nothing in the panel looks
    /// like AI (no repair chip).
    var aiReady = false
    /// A repaired source in the editor, waiting for Accept or Revert.
    var repair: PendingRepair?
    struct PendingRepair {
        let original: String
        /// One, or two when the source reads two ways; `shown` is in the editor.
        let proposals: [Repair.Proposal]
        var shown = 0
        var fixed: String { proposals[shown].equation.source }
        /// The shown one was written by Apple Intelligence, not by a rule (the row says so only
        /// then): \betaa's first reading can be the model's, its second the rule's.
        var byModel: Bool { proposals[shown].byModel }
    }
    /// The last repair found nothing that compiles, or failed; cleared by the next render.
    var repairNote: String?
    /// The span the shown repair wrote, or around what it deleted, for the source editor to flash.
    var repairMark: EditorMark?
    /// The error box is open under this rectangle on screen (the underlined token, or the
    /// indicator); BoxLayer draws it. Closed by an edit, Esc, a click outside, Fix or Accept.
    var boxAnchor: NSRect?
    /// The box itself, for the panel to tell a click in it from a click outside.
    @ObservationIgnored let boxView = AnchorView()
    /// Opened by a click (or by using it: Repair), not by the pointer resting: leaving does not
    /// close it.
    @ObservationIgnored private var boxPinned = false
    @ObservationIgnored private var overToken: NSRect?
    @ObservationIgnored private var overBox = false
    @ObservationIgnored private var hoverTask: Task<Void, Never>?

    /// The pointer on the underlined token (its rectangle on screen) or off it (nil).
    func hover(token rect: NSRect?) { overToken = rect; reconsiderHover() }
    /// The pointer on the box or off it: on its way from the token, the box stays.
    func hover(box inside: Bool) { overBox = inside; reconsiderHover() }

    /// Open after a short rest on the token (a pass over it opens nothing); close a moment after
    /// the pointer leaves both, so the gap between them can be crossed.
    private func reconsiderHover() {
        hoverTask?.cancel()
        guard !boxPinned else { return }
        if let rect = overToken, boxAnchor == nil {
            hoverTask = Task { [weak self] in
                guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
                self?.boxAnchor = rect
            }
        } else if overToken == nil, !overBox, boxAnchor != nil {
            hoverTask = Task { [weak self] in
                guard (try? await Task.sleep(for: .milliseconds(350))) != nil else { return }
                self?.boxAnchor = nil
            }
        }
    }

    func pinBox(at rect: NSRect?) {
        hoverTask?.cancel()
        boxPinned = rect != nil
        boxAnchor = rect
    }

    /// Closing the box stops the repair it started: it would land unseen.
    func closeBox() {
        cancelRepair()
        pinBox(at: nil)
    }

    func cancelRepair() {
        repairTask?.task.cancel()
        repairTask = nil
        repairing = false
    }

    /// The error's token is in the source's visible part (CodeEditor reports it).
    var errorInView = true
    /// Asks the source editor to scroll the error into view and open the box at it.
    var revealRequest = 0
    func revealError() { revealRequest += 1 }
    func errorVisible(_ visible: Bool) { if errorInView != visible { errorInView = visible } }
    /// A reopen that found no equation: shown over `error` until the next render or reopen, so a
    /// render error it covers comes back (HIG accessibility.md:92, no time-boxed messages).
    var openError: String?
    /// The panel stays open when another window takes the keys. For this run only, not saved.
    var pinned = false
    /// The preamble editor is open. Here rather than in the view: the app delegate unfolds the
    /// panel when it changes. Not saved.
    var showPreamble = false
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
    /// Opens the settings window (the app delegate's).
    @ObservationIgnored var onOpenSettings: () -> Void = {}
    /// Everything the settings window sets is at its default. The editor's own state
    /// (preamble, background, format, box heights) is not a setting.
    var settingsAreDefault: Bool { options == CompileOptions() && shortcut == .standard && !opensAtLogin && usesAI && showsInDock && editorScheme == .standard && fontSize == Model.defaultFontSize }

    func resetSettings() {
        options = CompileOptions()
        shortcut = .standard
        if opensAtLogin { setOpensAtLogin(false) }
        usesAI = true
        showsInDock = true
        editorScheme = .standard
        fontSize = Model.defaultFontSize
    }
    /// The editors' colours (General). Saved.
    var editorScheme = EditorScheme.named(UserDefaults.standard.string(forKey: "editorScheme")) {
        didSet { UserDefaults.standard.set(editorScheme.name, forKey: "editorScheme") }
    }
    /// A Dock icon (and the App menu while active) besides the menu bar one; off, Hbar is a
    /// menu bar app only. On by default: the system may hide the menu bar icon
    /// (the-menu-bar.md:175).
    var showsInDock = UserDefaults.standard.object(forKey: "showsInDock") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(showsInDock, forKey: "showsInDock")
            // leaving the Dock deactivates Hbar and the system then hands the front to the
            // previous app, sometimes after Hbar took it back (logged: 20 ms later), so the
            // settings fell behind: take it back whenever that happens in the next 0.5 s. Plain
            // activate() is refused here when toggled fast; the forced one is not (Activating).
            let key = NSApp.keyWindow
            if !showsInDock { leftDock = .now }
            applyDockPolicy()
            guard !showsInDock else { return }
            let front: @MainActor @Sendable () -> Void = {
                (NSApp as Activating).activate(ignoringOtherApps: true)
                key?.makeKeyAndOrderFront(nil)
            }
            front()
            let centre = NSWorkspace.shared.notificationCenter
            let token = centre.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
                guard note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication != .current else { return }
                MainActor.assumeIsolated { front() }
            }
            // a switch to another app the person makes within the 0.5 s is undone too
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { centre.removeObserver(token) }
        }
    }
    func applyDockPolicy() {
        NSApp.setActivationPolicy(showsInDock ? .regular : .accessory)
    }
    /// When the Dock icon was last turned off: the switch deactivates Hbar for a moment
    /// (above), which is not the person leaving for another app.
    @ObservationIgnored var leftDock = Date.distantPast
    var leavingDock: Bool { Date.now.timeIntervalSince(leftDock) < 0.5 }
    /// Hbar's own switch for AI repair (the Apple Intelligence pane); Apple Intelligence itself
    /// is the system's switch, for every app. Off, Hbar shows nothing of the feature.
    var usesAI = UserDefaults.standard.object(forKey: "usesAppleIntelligence") as? Bool ?? true {
        didSet { UserDefaults.standard.set(usesAI, forKey: "usesAppleIntelligence") }
    }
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
        Equation(source: source, preamble: preamble, mode: mode, fontSize: reopenedSize ?? fontSize, background: backgroundIsColour ? backgroundColour : nil)
    }

    /// What a render depends on: changing either re-renders. pdflatex cannot take fonts by
    /// name, so the app leaves them out there (the settings say so) rather than failing. `ai`
    /// (Hbar's switch) is in it so that flipping the switch shows or hides the repair at once.
    struct Job: Equatable { let equation: Equation; let options: CompileOptions; var ai = true }
    var job: Job {
        var o = options
        if o.engine == .pdflatex { (o.textFont, o.mathFont) = ("", "") }
        o.separateMathFont = false // UI state: toggling it alone must not re-render
        return Job(equation: equation, options: o, ai: usesAI)
    }

    /// Called from .task(id: job): SwiftUI cancels it when the job changes, which is the debounce.
    func render(_ job: Job) async {
        openError = nil // the job changed: a new action
        repairNote = nil
        checkingRules = false
        if let running = repairTask, running.job != job { cancelRepair() } // edited: the repair is for an old source
        guard !job.equation.source.allSatisfy(\.isWhitespace) else { pdf = nil; error = nil; errorSpan = nil; repairable = nil; quickFix = nil; return }
        guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
        let start = Date()
        // an edit cancels this task (.task(id:)): TeX is killed rather than left to finish
        let stop = RenderStop()
        let result = await withTaskCancellationHandler {
            await Task.detached { Result { try HbarCore.renderReporting(job.equation, options: job.options, stop: stop) } }.value
        } onCancel: { stop.stop() }
        guard !Task.isCancelled else { return }
        // asked per render, not per draw (a call into the system); Apple Intelligence can be
        // turned on or off while Hbar runs
        aiReady = job.ai && Repair.unavailableReason == nil
        switch result {
        case .success(let (data, unresolved)):
            pdf = data; pdfEquation = job.equation; error = nil; errorSpan = nil; quickFix = nil
            // nothing left for the error box to say, unless a repair waits for Accept or Revert
            if repair == nil { closeBox() }
            // removing them is a rule, and rules come with the AI feature only
            repairable = unresolved.isEmpty || !aiReady ? nil : (job, .unresolved(unresolved))
            lastRender = "\(job.options.engine.rawValue), " + String(format: "%.2f s", Date().timeIntervalSince(start))
        case .failure(let e):
            // the last good render is not this source's
            pdf = nil
            error = "\(e)"
            errorSpan = (e as? TeXError)?.sourceRange.map { EditorSpan(range: $0, text: job.equation.source) }
            errorUndefined = (e as? TeXError)?.undefined
            quickFix = nil
            if aiReady, let tex = e as? TeXError, Repair.canTry(job.equation, error: tex) {
                repairable = (job, .error(tex))
                // the rules' fix, shown in the box before anyone asks; in this task, so an edit
                // stops it with the render. Without the background: the box shows its render
                // on the card, and only the source is applied
                var plain = job.equation
                plain.background = nil
                checkingRules = true
                let fix = try? await Repair.ruleRepair(for: plain, error: tex, options: job.options)
                guard !Task.isCancelled else { return }
                checkingRules = false
                quickFix = fix.map { (job, $0) }
            } else {
                repairable = nil
            }
        }
    }

    /// The rules' repair of the shown error, found right after it (Repair.ruleRepair): the box
    /// offers it as its button, applied without asking again.
    var quickFix: (job: Job, proposal: Repair.Proposal)?

    /// What the quick fix writes in the source, or removes (Repair.fixLabel), for the box's button.
    var quickFixLabel: (text: String, removes: Bool)? {
        guard let (fixJob, proposal) = quickFix, fixJob == job else { return nil }
        return Repair.fixLabel(from: fixJob.equation.source, to: proposal.equation.source)
    }

    /// The quick fix's formula typeset (its compile check's PDF), at the box's text size: a
    /// page at the equation's font size, scaled to 15 pt.
    var quickFixImage: (image: NSImage, size: CGSize)? {
        guard let (fixJob, proposal) = quickFix, fixJob == job, let pdf = proposal.pdf,
              let image = NSImage(data: pdf), fixJob.equation.fontSize > 0 else { return nil }
        let k = 15 / fixJob.equation.fontSize
        return (image, CGSize(width: image.size.width * k, height: image.size.height * k))
    }

    /// The rules' fix, written at once (Antidote) and the box closed: ⌘Z takes it back. Only a
    /// repair by the model or a reading waits for Accept or Revert (HIG generative-ai.md:10, :34).
    func applyQuickFix() {
        guard let (fixJob, proposal) = quickFix, fixJob == job, !repairing else { return }
        write(proposal.equation.source)
        closeBox()
    }

    /// Asks the rules, then the on-device model, for a source that compiles and puts it in the
    /// editor, where the preview renders it; the person accepts or reverts it (HIG
    /// generative-ai.md:34). The next edit cancels it (render).
    func startRepair() {
        // not done: after an edit the button stays through the debounce, where a click does
        // nothing (the job changed); hiding it would flicker at every keystroke, dimming it is
        // the other option
        guard let (failed, problem) = repairable, failed == job, !repairing else { return }
        // using the box keeps it: the repair lands in it even if the pointer wanders off
        if let anchor = boxAnchor { pinBox(at: anchor) }
        repairing = true
        repairTask = (failed, Task { await askRepair(failed, problem) })
    }

    private func askRepair(_ failed: Job, _ problem: Problem) async {
        // cancelled: render already reset the state, which a newer repair may own
        defer { if !Task.isCancelled { repairing = false; repairTask = nil } }
        do {
            let proposals: [Repair.Proposal]
            switch problem {
            case .error(let tex): proposals = try await Repair.propose(for: failed.equation, error: tex, options: failed.options)
            case .unresolved(let keys): proposals = await Repair.withoutReferences(failed.equation, keys: keys, options: failed.options).map { [$0] } ?? []
            }
            guard !Task.isCancelled, job == failed else { return } // edited meanwhile: the answer is for an old source
            guard !proposals.isEmpty else {
                repairNote = "No repair found."
                return
            }
            land(proposals)
        } catch {
            guard !Task.isCancelled else { return }
            repairNote = "Repair failed: \(error.localizedDescription)"
        }
    }

    /// Puts a repair in the editor, waiting for Accept or Revert.
    private func land(_ proposals: [Repair.Proposal]) {
        let pending = PendingRepair(original: source, proposals: proposals)
        repair = pending
        write(pending.fixed)
    }

    /// A repair in the editor, its change flashed.
    private func write(_ fixed: String) {
        let original = source
        source = fixed
        repairMark = EditorMark(range: Repair.markedRange(from: original, to: fixed))
        // the old error goes now: the fix compiled, and its own render waits for the debounce
        error = nil
        errorSpan = nil
        repairable = nil
        quickFix = nil
    }

    func acceptRepair() { repair = nil; closeBox() }

    /// The other reading, when there are two (HIG generative-ai.md:40, alternate results).
    func showOtherRepair() {
        guard var pending = repair, pending.proposals.count > 1 else { return }
        pending.shown = (pending.shown + 1) % pending.proposals.count
        repair = pending // before the source, so its didSet sees the shown proposal
        source = pending.fixed
        repairMark = EditorMark(range: Repair.markedRange(from: pending.original, to: pending.fixed))
    }

    func revertRepair() {
        guard let original = repair?.original else { return }
        repair = nil
        source = original
    }

    func copy() {
        guard let data = exported else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setData(data, forType: format == .pdf ? .pdf : .png)
    }

    /// The rendered equation in the chosen format.
    private var exported: Data? {
        guard let pdf, let pdfEquation else { return nil }
        return format == .pdf ? pdf : png(fromPDF: pdf, of: pdfEquation)
    }

    /// Reopen an equation from a PDF (pasted from Keynote, dropped from Finder) or a dropped PNG
    /// of ours. `load` and the scan run off the main thread: the data is untrusted and can be
    /// large. `notFound` says where the equation was looked for and what to do instead.
    func open(notFound: String, _ load: @escaping @Sendable () -> Data?) async {
        openError = nil
        let eq = await Task.detached { load().flatMap { LaTeXiT.equation(inPDF: $0) } }.value
        guard let eq else { openError = notFound; return }
        if eq.preamble != preamble {
            // before the assignment, so its didSet does not save it
            preambleIsForeign = eq.preamble != Model.savedPreamble
            preamble = eq.preamble
        }
        (source, mode, reopenedSize) = (eq.source, eq.mode, eq.fontSize)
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

    /// A file to drag out: Keynote and Finder take a file more reliably than raw data.
    func dragItem() -> NSItemProvider {
        guard let data = exported else { return NSItemProvider() }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("equation." + format.rawValue.lowercased())
        try? data.write(to: url)
        return NSItemProvider(contentsOf: url) ?? NSItemProvider()
    }
}

/// The vector PDF, or a PNG for apps that take no PDF.
enum ExportFormat: String, CaseIterable {
    case pdf = "PDF", png = "PNG"
}

struct EditorView: View {
    @Bindable var model: Model
    /// Box heights, dragged by their grips and remembered.
    @AppStorage("sourceHeight") private var sourceHeight = 150.0
    @AppStorage("previewHeight") private var previewHeight = 170.0
    @AppStorage("preambleHeight") private var preambleHeight = 180.0
    @Environment(\.colorScheme) private var scheme
    /// HIG accessibility.md:96: no motion under Reduce Motion.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var modeSelection
    @Namespace private var backgroundSelection
    private var toggle: Animation? { reduceMotion ? nil : Motion.toggle }
    private var unfold: Animation? { reduceMotion ? nil : Motion.unfold }
    /// Between neighbouring icon buttons: the HIG gives no macOS value, and SwiftUI's default 8
    /// read as wide. Groups split by a divider keep the default around it.
    private static let iconSpacing = 6.0

    /// From the glass's edges to the boxes (12 read as a thick border).
    static let inset = 8.0

    var body: some View {
        editor
            .padding(Self.inset)
            .frame(width: 560)
            // the error box, over everything in the panel but outside the editor's clipping
            .overlay { BoxLayer(model: model) }
            // the hosting view is taller than the content (place): content stays at the top
            // instead of centring
            .frame(maxHeight: .infinity, alignment: .top)
            .font(Theme.ui)
            .foregroundStyle(Theme.text)
            // no animation unless a control asks for one below (`.animation(_:value:)` wins,
            // being nearer): the panel resizes in one step on everything else, and an animated
            // NSTextView height left stale lines in the preamble's editor
            .transaction { $0.animation = nil }
            .task(id: model.job) { await model.render(model.job) }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first, url.isFileURL else { return false }
                Task { await model.open(notFound: "That file holds no Hbar or LaTeXiT equation. Drop a PDF from either, or a PNG from Hbar.") { Model.readDropped(url) } }
                return true
            }
    }

    /// The hint says what the mode does, so the four buttons are not cryptic; the example sits
    /// on its own line so wrapping never splits it.
    private func modeHint(_ mode: Mode) -> String {
        switch mode {
        case .display: "Display: an equation on its own line,\nfull-size fractions, limits above and below."
        case .inline: "Inline: maths inside a sentence,\nsmall fractions, limits on the side."
        case .text: "Text: words, with $...$ around the maths."
        case .align: "Align: several lines, split by \\\\ and aligned at &\na &= b \\\\ c &= d"
        }
    }

    /// Two sections, each with its controls in a row above its box (HIG layout.md:12, grouped;
    /// toolbars.md:87, a toolbar on top of what it acts on): the code, then the equation. One
    /// spacing throughout, so the display row sits as far from the source as from the preview.
    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            code
            display
        }
        // the preamble unrolls, the boxes below slide, with the glass's edge (place)
        .animation(unfold, value: model.showPreamble)
    }

    private var code: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                // the whole label toggles, not only the chevron
                Button { model.showPreamble.toggle() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right")
                            .imageScale(.small)
                            .rotationEffect(.degrees(model.showPreamble ? 90 : 0))
                            .animation(toggle, value: model.showPreamble)
                        Text("Preamble")
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                    .hoverText()
                }
                .buttonStyle(.plain)
                Spacer()
                Button("Open from Clipboard", systemImage: "doc.on.clipboard") {
                    // a PNG too: Hbar's own Copy PNG (public types only, never an app's private ones)
                    let data = NSPasteboard.general.data(forType: .pdf) ?? NSPasteboard.general.data(forType: .png)
                    Task { await model.open(notFound: "The clipboard holds no Hbar or LaTeXiT equation. Copy one from your slides first.") { data } }
                }
                .help("Open the equation on the clipboard")
                // app-wide, not the code's: kept apart (toolbars.md:70)
                Divider().frame(height: 16)
                HStack(spacing: Self.iconSpacing) {
                    // a button behaving like a toggle (toggles.md:22): outline off, filled in the
                    // accent colour on, so not by colour alone (toggles.md:12)
                    Button { model.pinned.toggle() } label: {
                        // inside the label: Chip's own foreground style would win over one outside
                        Label("Pin", systemImage: model.pinned ? "pin.fill" : "pin")
                            .foregroundStyle(model.pinned ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Theme.text))
                            // speed 2: the replace effect's own pace took ~0.5 s, slow next to the other toggles
                            .contentTransition(.symbolEffect(.replace, options: .speed(2))) // HIG motion.md:18
                            .animation(toggle, value: model.pinned)
                    }
                    .accessibilityAddTraits(model.pinned ? .isSelected : [])
                    .help(model.pinned ? "Pinned: stays open over other windows" : "Keep open over other windows")
                    Button("Settings", systemImage: "gearshape") { model.onOpenSettings() }
                        .help("Settings (⌘,)")
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(Chip(selected: true))
            if model.preambleIsForeign {
                HStack {
                    Text("Preamble from the reopened equation, not saved as yours")
                        .font(Theme.note).foregroundStyle(Theme.textMuted)
                    Spacer()
                    Button("Use mine", action: model.useOwnPreamble).buttonStyle(Chip(selected: true))
                }
            }
            if model.showPreamble {
                CodeEditor(text: $model.preamble, label: "Preamble", scheme: model.editorScheme)
                    .card(model.editorScheme)
                    .frame(height: preambleHeight)
                    .overlay(alignment: .bottom) { ResizeGrip(height: $preambleHeight) }
                    .transition(.modifier(active: Unroll(shown: 0), identity: Unroll(shown: 1)))
            }
            CodeEditor(text: $model.source, label: "Source", identifier: .source, mark: model.repairMark, tint: model.errorSpan,
                       flowing: model.repairing, lit: model.boxAnchor != nil, onTintClick: { model.pinBox(at: $0) },
                       onTintHover: { model.hover(token: $0) }, onTintVisible: { model.errorVisible($0) },
                       onScroll: { model.closeBox() }, reveal: model.revealRequest, onEdit: { model.closeBox() },
                       scheme: model.editorScheme)
                .overlay {
                    // fades only when the source empties or fills, not when the panel opens
                    ZStack {
                        if model.source.isEmpty {
                            hint(modeHint(model.mode), symbol: "curlybraces", sizedFor: Mode.allCases.map(modeHint))
                                .transition(Motion.fade)
                        }
                    }
                    .animation(Motion.fadeIn, value: model.source.isEmpty)
                }
                .card(model.editorScheme)
                .frame(height: sourceHeight)
                .overlay(alignment: .bottom) { ResizeGrip(height: $sourceHeight) }
        }
    }

    private var display: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 2) {
                    ForEach(Mode.allCases, id: \.self) { mode in
                        Button(String(describing: mode)) { model.mode = mode }
                            .buttonStyle(Chip(selected: model.mode == mode, segmented: true))
                            .accessibilityAddTraits(model.mode == mode ? .isSelected : [])
                            .matchedGeometryEffect(id: mode, in: modeSelection)
                    }
                }
                .selectionCard(model.mode, in: modeSelection)
                .animation(toggle, value: model.mode)
                .padding(2)
                .background(Theme.textDim.opacity(0.2), in: RoundedRectangle(cornerRadius: 7))
                Spacer()
                // what lands on the slide: its format, its background, and the copy itself
                HStack(spacing: Self.iconSpacing) {
                    // one of a flat list in little room (HIG pop-up-buttons.md:11, :17), drawn as
                    // the row's other cards: the system pop-up drew as a grey glass capsule
                    Menu {
                        Picker("Format", selection: $model.format) {
                            ForEach(ExportFormat.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    } label: {
                        HStack(spacing: 3) {
                            Text(model.format.rawValue)
                            Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(.secondary)
                                .accessibilityHidden(true) // shown, not read: else VoiceOver stopped twice on the menu
                        }
                    }
                    .menuStyle(.button)
                    .buttonStyle(Chip(selected: true))
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Format")
                    .accessibilityValue(model.format.rawValue)
                    .help("Format of the dragged and copied equation")
                    backgroundPicker
                    // symbols over text (HIG toolbars.md:42), the standard Copy one (icons.md:37) under
                    // its pre-macOS 15 name; the title stays as VoiceOver label
                    Button("Copy \(model.format.rawValue)", systemImage: "doc.on.doc", action: model.copy)
                        .keyboardShortcut("c", modifiers: [.command, .shift])
                        .disabled(model.pdf == nil)
                        .help("Copy \(model.format.rawValue) (⇧⌘C)")
                        .labelStyle(.iconOnly)
                        .buttonStyle(Chip(selected: true))
                }
            }
            preview
        }
    }

    /// Transparent, or a colour shown as a swatch; the colour chip opens the system colour panel.
    /// Images only, no text in either segment (HIG segmented-controls.md:21), a tooltip on each (:33).
    private var backgroundPicker: some View {
        HStack(spacing: 2) {
            Button("Transparent background", systemImage: "checkerboard.rectangle") {
                model.backgroundIsColour = false
                NSColorPanel.shared.orderOut(nil)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(Chip(selected: !model.backgroundIsColour, segmented: true))
            .accessibilityAddTraits(model.backgroundIsColour ? [] : .isSelected)
            .matchedGeometryEffect(id: false, in: backgroundSelection)
            .help("Transparent background")
            Button {
                model.backgroundIsColour = true
                ColourPanel.shared.show(model.backgroundColour) { [model] in model.backgroundColour = $0 }
            } label: {
                let c = model.backgroundColour
                // round, as the system's colour choices (System Settings > Appearance): a white
                // rounded square read as a selected chip's card. In checkerboard.rectangle's
                // Body frame (18 x 14 pt), so both segments match
                Circle()
                    .fill(Color(.sRGB, red: c.red, green: c.green, blue: c.blue))
                    .overlay(Circle().stroke(Theme.textDim, lineWidth: 0.5)) // white on the card
                    .frame(width: 14, height: 14)
                    .frame(width: 18, height: 14)
            }
            .buttonStyle(Chip(selected: model.backgroundIsColour, segmented: true))
            .accessibilityAddTraits(model.backgroundIsColour ? .isSelected : [])
            .matchedGeometryEffect(id: true, in: backgroundSelection)
            .accessibilityLabel("Background colour")
            .help("Coloured background; click to choose the colour")
        }
        .selectionCard(model.backgroundIsColour, in: backgroundSelection)
        .animation(toggle, value: model.backgroundIsColour)
        .padding(2)
        .background(Theme.textDim.opacity(0.2), in: RoundedRectangle(cornerRadius: 7))
    }

    private var preview: some View {
        // dark mode: a transparent page's ink drawn light on the dark card, colours kept on their
        // hue (HIG Dark Mode > Icons and images: adapt an asset that suits only one mode). On
        // screen only: the copied and dragged equation keep their colours. A coloured page shows as is.
        let lightInk = scheme == .dark && !model.backgroundIsColour
        let image = model.pdf.flatMap { NSImage(data: $0) }
        // leaves with the editor's hint, at the keystroke (a source of spaces too): waiting for the
        // equation, it faded out over it, both centred. A failed source keeps the preview empty:
        // the error is in the editor
        let showsHint = image == nil && model.source.isEmpty
        return ZStack {
            Color.clear.cardBackground(radius: 6)
            if let image {
                let equation = Image(nsImage: image).resizable().scaledToFit()
                Group {
                    if lightInk { equation.colorInvert().hueRotation(.degrees(180)) } else { equation }
                }
                .padding(8)
                .onDrag { model.dragItem() }
                .transition(.identity) // the equation shows at once; only the hint fades
            } else if showsHint {
                hint("Drag the equation into your slides.", symbol: "function")
                    .transition(Motion.fade)
                    .zIndex(1) // else its fade-out is drawn under the opaque card
            }
        }
        .animation(Motion.fadeIn, value: showsHint)
        .frame(height: previewHeight)
        .overlay(alignment: .topTrailing) { if model.indicatorShown { IssueIndicator(model: model).padding(6) } }
        .overlay(alignment: .bottom) { ResizeGrip(height: $previewHeight) }
    }

    /// An empty box: a symbol over the sentence, the sentence left out when the box is too short
    /// for both with 8 pt to spare above and below (boxes shrink to 60 pt). `sizedFor`: every
    /// text the box can hold, so the choice is the same for each and a mode switch never adds
    /// or removes the sentence.
    private func hint(_ s: String, symbol: String, sizedFor all: [String] = []) -> some View {
        // a new text (a mode switch) fades out the old one, then fades in
        let text = ZStack {
            Text(s).font(Theme.hint).foregroundStyle(Theme.placeholder)
                .id(s)
                .transition(Motion.fadeAfter)
        }
        .animation(Motion.fadeIn, value: s)
        // the text's colour (color.md:92, placeholder): hierarchy by size only
        let image = Image(systemName: symbol).font(Theme.hintSymbol).imageScale(.large).foregroundStyle(Theme.placeholder)
        return ViewThatFits(in: .vertical) {
            VStack(spacing: 8) {
                image.accessibilityHidden(true)
                ZStack {
                    ForEach(all.indices, id: \.self) { Text(all[$0]).font(Theme.hint).hidden() }
                        .accessibilityHidden(true)
                    text
                }
            }
            .padding(.vertical, 8)
            image.accessibilityLabel(s) // the sentence still reaches VoiceOver
        }
        .multilineTextAlignment(.center).padding(.horizontal, 16).allowsHitTesting(false)
    }
}

private extension View {
    /// Editor on its scheme's background.
    func card(_ scheme: EditorScheme) -> some View {
        padding(4).cardBackground(radius: 6, fill: Color(nsColor: scheme.background))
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
/// In a segmented group (`segmented`) the group draws one card behind every segment
/// (`selectionCard`), so it can slide under the labels to the newly selected one.
struct Chip: ButtonStyle {
    let selected: Bool
    var segmented = false
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, selected: selected, card: selected && !segmented) }

    private struct Label: View {
        let configuration: ButtonStyleConfiguration
        let selected: Bool
        let card: Bool
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            configuration.label
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .foregroundStyle(selected ? Theme.text : Theme.textMuted)
                .hoverFill() // over the card, under the label
                .background { if card { Color.clear.cardBackground(radius: 5) } }
                .opacity(enabled ? (configuration.isPressed ? 0.6 : 1) : 0.4)
                .contentShape(Rectangle())
        }
    }
}

extension View {
    /// A segmented group's selected card: one shape, behind all segments, on the segment
    /// registered under `selected` (`.matchedGeometryEffect(id:in:)` on each), so it slides there
    /// as a native segmented control's does. Drawn per chip, it passed over the labels.
    func selectionCard(_ selected: some Hashable, in group: Namespace.ID) -> some View {
        background {
            Color.clear.cardBackground(radius: 5)
                .matchedGeometryEffect(id: selected, in: group, isSource: false)
        }
    }

    /// Pointer feedback for the app's own controls (native ones bring theirs): a fill fading in
    /// under the pointer, no movement (HIG motion.md:16; a tint, not scale, for controls with
    /// little room around them, pointing-devices.md:57). None on a disabled control.
    func hoverFill(radius: Double = 5) -> some View { modifier(Hover(radius: radius)) }
    /// The same for bare text buttons (checkboxes, disclosure): their muted text brightens to
    /// the label colour, where a fill would box the text.
    func hoverText() -> some View { modifier(Hover(radius: nil)) }
}

private struct Hover: ViewModifier {
    /// The fill's corner radius; nil brightens the text instead.
    let radius: Double?
    @ViewState private var inside = false
    @Environment(\.isEnabled) private var enabled
    func body(content: Content) -> some View {
        let on = inside && enabled
        Group {
            if let radius {
                content.background(Theme.hover.opacity(on ? 1 : 0), in: RoundedRectangle(cornerRadius: radius))
            } else {
                content.foregroundStyle(on ? Theme.text : Theme.textMuted)
            }
        }
        .onHover { inside = $0 }
        // deeper than the panel's outermost `.transaction`, so it wins over it
        .animation(Motion.hover, value: on)
    }
}

/// Shows its content from the top down without resizing it (a mask grows), so an NSTextView
/// inside keeps its size: animating its height left stale lines.
struct Unroll: ViewModifier {
    let shown: Double
    func body(content: Content) -> some View {
        content.mask(alignment: .top) { Rectangle().scaleEffect(x: 1, y: shown, anchor: .top) }
    }
}

/// Short and precise (HIG motion.md:15), and skipped under Reduce Motion (accessibility.md:96).
/// The unfold's curve is shared by SwiftUI (the preamble unrolling) and Core Animation (the
/// glass's edge, AppDelegate.place), so both move together. It starts slowly: the glass starts
/// a run-loop turn after SwiftUI, a gap a fast start would show.
enum Motion {
    static let toggle = Animation.snappy(duration: 0.2)
    /// A colour fade, kept under Reduce Motion: nothing moves.
    static let hover = Animation.easeOut(duration: 0.15)
    /// Hints coming and going, kept under Reduce Motion: a fade replaces motion there (HIG
    /// accessibility.md:100). In over 0.15 s, out over 0.1 s.
    static let fadeIn = Animation.easeOut(duration: 0.15)
    static let fadeOutDuration = 0.1
    static let fadeOut = Animation.easeIn(duration: fadeOutDuration)
    // computed: AnyTransition is not Sendable, so it cannot be a shared stored constant
    static var fade: AnyTransition { .asymmetric(insertion: .opacity.animation(fadeIn), removal: .opacity.animation(fadeOut)) }
    /// A hint replaced by another (a mode switch): the new one waits for the old to fade out,
    /// so the two never overlap.
    static var fadeAfter: AnyTransition {
        .asymmetric(insertion: .opacity.animation(fadeIn.delay(fadeOutDuration)), removal: .opacity.animation(fadeOut))
    }
    static let unfoldDuration = 0.3
    static let curve = [0.4, 0.0, 0.2, 1.0]
    static let unfold = Animation.timingCurve(curve[0], curve[1], curve[2], curve[3], duration: unfoldDuration)
    /// The AI pane's logo taking or losing its colour: the same curve, slower, since nothing
    /// waits on it.
    static let sweep = Animation.timingCurve(curve[0], curve[1], curve[2], curve[3], duration: 0.6)
}
