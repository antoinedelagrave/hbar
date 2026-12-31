import AppKit
import HbarCore

/// The About window and update check, from the App menu and the menu bar icon's menu (HIG The
/// menu bar > App menu: About first, on its own; app-wide items after Settings, in its group).
@MainActor
enum About {
    static let repository = URL(string: "https://github.com/antoinedelagrave/hbar")!
    static let upgrade = "brew upgrade --cask hbar"

    /// The standard About panel: icon, name, version, copyright, and the project's page.
    static func show() {
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        let credits = NSAttributedString(string: "github.com/antoinedelagrave/hbar", attributes: [
            .link: repository, .font: NSFont.systemFont(ofSize: NSFont.systemFontSize), .paragraphStyle: centred,
        ])
        (NSApp as Activating).activate(ignoringOtherApps: true) // plain activate() is refused from the icon's menu
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Hbar",
            .applicationVersion: HbarCore.version,
            .version: "", // the build number is the version too: it would repeat in brackets
            .credits: credits,
            NSApplication.AboutPanelOptionKey(rawValue: "Copyright"): "Copyright © 2026 Antoine de Lagrave. MIT License.",
        ])
    }

    private struct Release: Decodable { let tagName: String; let htmlUrl: String }
    private static var checking = false

    /// What went wrong, and what to do about it (HIG Writing: error messages say what to do).
    private struct CheckFailed: LocalizedError {
        let status: Int?
        var errorDescription: String? {
            "GitHub's reply was not a release" + (status.map { " (HTTP \($0))" } ?? "") + ". Try again later."
        }
    }

    /// Asks GitHub for the latest release, only when chosen. Hbar comes from a Homebrew cask
    /// and cannot replace itself: a newer release gets the brew command. The reply is
    /// untrusted: the download stops past 1 MB (the real one is ~2 KB), the tag must read as a
    /// version, and only a release page of this repository is opened.
    static func checkForUpdates() async {
        // one check at a time: a second click while the first waits would stack a second alert
        guard !checking else { return }
        checking = true
        defer { checking = false }
        // now, at the click: forcing it after the wait would steal the keys from whatever the
        // person turned to meanwhile, and plain activate() is refused from the icon's menu
        (NSApp as Activating).activate(ignoringOtherApps: true)
        let alert = NSAlert()
        do {
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/antoinedelagrave/hbar/releases/latest")!, timeoutInterval: 15)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode
            guard status == 200 else { bytes.task.cancel(); throw CheckFailed(status: status) }
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > 1 << 20 { bytes.task.cancel(); throw CheckFailed(status: status) }
            }
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            guard let release = try? decoder.decode(Release.self, from: data),
                  let newer = isNewer(release.tagName)
            else { throw CheckFailed(status: status) }
            if newer {
                alert.messageText = "Hbar \(release.tagName.drop { $0 == "v" }) is available."
                alert.informativeText = "You have \(HbarCore.version). Update it with Homebrew:\n\(upgrade)"
                alert.addButton(withTitle: "Copy Command")
                alert.addButton(withTitle: "View Release")
                alert.addButton(withTitle: "Done")
                NSApp.activate()
                switch alert.runModal() {
                case .alertFirstButtonReturn:
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(upgrade, forType: .string)
                case .alertSecondButtonReturn:
                    let page = release.htmlUrl.hasPrefix(repository.absoluteString + "/releases/") ? URL(string: release.htmlUrl) : nil
                    NSWorkspace.shared.open(page ?? repository.appendingPathComponent("releases"))
                default: break
                }
                return
            }
            alert.messageText = "Hbar \(HbarCore.version) is the latest version."
        } catch {
            alert.messageText = "Hbar couldn't check for updates."
            alert.informativeText = error.localizedDescription
        }
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        alert.runModal()
    }
}
