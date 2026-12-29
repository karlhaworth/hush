import AppKit
import HushCore
import HushSystem

@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    var shortcutWorks = true { didSet { update() } }

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let toggleItem = NSMenuItem()
    private let shortcutItem = NSMenuItem()
    private let micItem = NSMenuItem()
    private var appItems: [CallApp: NSMenuItem] = [:]
    private var permissionItems: [CallApp: NSMenuItem] = [:]
    private var status = HushStatus()

    private let toggle: () -> Void
    private let openPreferences: () -> Void
    private let copyDiagnostics: () -> Void
    private let requestAccess: (CallApp) -> Void

    init(
        toggle: @escaping () -> Void, openPreferences: @escaping () -> Void,
        copyDiagnostics: @escaping () -> Void, requestAccess: @escaping (CallApp) -> Void
    ) {
        self.toggle = toggle
        self.openPreferences = openPreferences
        self.copyDiagnostics = copyDiagnostics
        self.requestAccess = requestAccess
        super.init()
        build()
        item.menu = menu
        update()
    }

    func show(_ status: HushStatus) {
        self.status = status
        update()
    }

    func menuNeedsUpdate(_ menu: NSMenu) { update() }

    private func build() {
        menu.autoenablesItems = false
        menu.delegate = self
        setAction(toggleItem, #selector(toggleClicked))
        menu.addItem(toggleItem)
        shortcutItem.isEnabled = false
        menu.addItem(shortcutItem)
        micItem.isEnabled = false
        menu.addItem(micItem)
        menu.addItem(.separator())

        for app in CallApp.allCases {
            let row = NSMenuItem()
            row.isEnabled = false
            menu.addItem(row)
            appItems[app] = row

            let permission = NSMenuItem()
            permission.title = "Allow Hush to Mute \(app.displayName)…"
            permission.representedObject = app.rawValue
            permission.indentationLevel = 1
            setAction(permission, #selector(requestAccessClicked))
            menu.addItem(permission)
            permissionItems[app] = permission
        }
        menu.addItem(.separator())

        let preferences = NSMenuItem(title: "Preferences…", action: nil, keyEquivalent: ",")
        setAction(preferences, #selector(preferencesClicked))
        menu.addItem(preferences)
        let diagnostics = NSMenuItem(title: "Copy Diagnostics", action: nil, keyEquivalent: "")
        setAction(diagnostics, #selector(diagnosticsClicked))
        menu.addItem(diagnostics)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Hush", action: #selector(NSApplication.terminate), keyEquivalent: "q"))
    }

    /// Changes items in place, so an open menu shows an app connecting or a call starting.
    private func update() {
        let indicator = status.indicator
        item.button?.image = StatusIcon.image(for: indicator)
        item.button?.toolTip = StatusIcon.description(for: indicator)

        toggleItem.title = status.isMuted ? "Unmute" : "Mute"
        shortcutItem.title = "Shortcut: \(Preferences.shortcut.description)" + (shortcutWorks ? "" : " (unavailable)")
        micItem.isHidden = status.micProblems.isEmpty
        micItem.title = status.micProblems.map { StatusText.micProblem($0, muted: status.isMuted) }.joined(separator: ", ")

        for app in CallApp.allCases {
            let connection = status.connections[app]
            let text = StatusText.app(connection, call: status.calls[app], outcome: status.outcomes[app])
            appItems[app]?.title = "\(app.displayName): \(text)"
            appItems[app]?.image = StatusIcon.dot(for: connection)
            // Offered even while the app is closed, so access can be set up ahead of a call.
            permissionItems[app]?.isHidden =
                !AccessibilityAccess.isInstalled(app) || AccessibilityAccess.isGranted(for: app)
        }
    }

    private func setAction(_ item: NSMenuItem, _ action: Selector) {
        item.target = self
        item.action = action
    }

    @objc private func toggleClicked() { toggle() }
    @objc private func preferencesClicked() { openPreferences() }
    @objc private func diagnosticsClicked() { copyDiagnostics() }

    @objc private func requestAccessClicked(_ sender: NSMenuItem) {
        guard let app = (sender.representedObject as? String).flatMap(CallApp.init) else { return }
        requestAccess(app)
    }
}
