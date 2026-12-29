import AppKit
import HushCore
import HushSystem
import ServiceManagement

@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    var shortcutWorks = true { didSet { updateIcon() } }

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let toggle: () -> Void
    private let changeShortcut: () -> Void
    private let copyDiagnostics: () -> Void
    private var status = HushStatus()

    init(toggle: @escaping () -> Void, changeShortcut: @escaping () -> Void, copyDiagnostics: @escaping () -> Void) {
        self.toggle = toggle
        self.changeShortcut = changeShortcut
        self.copyDiagnostics = copyDiagnostics
        super.init()
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        item.menu = menu
        updateIcon()
    }

    func show(_ status: HushStatus) {
        self.status = status
        updateIcon()
    }

    // Built on opening, so permissions and login state are always current.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(to: menu, status.isMuted ? "Unmute" : "Mute", #selector(toggleClicked))
        addNote(to: menu, "Shortcut: \(Preferences.shortcut.description)" + (shortcutWorks ? "" : " (unavailable)"))
        menu.addItem(.separator())

        for app in CallApp.allCases where AccessibilityAccess.isInstalled(app) {
            addNote(to: menu, "\(app.displayName): \(StatusText.call(status.calls[app], outcome: status.outcomes[app]))")
            if !AccessibilityAccess.isGranted(for: app) {
                add(to: menu, "Allow Hush to Mute \(app.displayName)…", #selector(requestAccess)).representedObject = app.rawValue
            }
        }
        for name in status.micProblems {
            addNote(to: menu, StatusText.micProblem(name, muted: status.isMuted))
        }
        menu.addItem(.separator())

        add(to: menu, "Change Shortcut…", #selector(changeShortcutClicked))
        let login = add(to: menu, "Open at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        add(to: menu, "Copy Diagnostics", #selector(copyDiagnosticsClicked))
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Hush", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        menu.addItem(quit)
    }

    private func updateIcon() {
        let attention = status.needsAttention || !shortcutWorks
        let symbol = attention ? "exclamationmark.triangle.fill" : status.isMuted ? "mic.slash.fill" : "mic"
        let text = (status.isMuted ? "Hush: muted" : "Hush: not muted") + (attention ? ", needs attention" : "")
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)
        item.button?.toolTip = text
    }

    @discardableResult
    private func add(to menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        menu.addItem(entry)
        return entry
    }

    private func addNote(to menu: NSMenu, _ title: String) {
        let entry = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        entry.isEnabled = false
        menu.addItem(entry)
    }

    @objc private func toggleClicked() { toggle() }
    @objc private func changeShortcutClicked() { changeShortcut() }
    @objc private func copyDiagnosticsClicked() { copyDiagnostics() }

    @objc private func requestAccess(_ sender: NSMenuItem) {
        guard let app = (sender.representedObject as? String).flatMap(CallApp.init) else { return }
        AccessibilityAccess.request(for: app)
        // Separate from Accessibility on some systems; needed only for the Slack shortcut.
        if app == .slack, !CGPreflightPostEventAccess() { CGRequestPostEventAccess() }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
