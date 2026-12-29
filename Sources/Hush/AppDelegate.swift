import AppKit
import HushCore
import HushSystem

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let interfaces = Dictionary(uniqueKeysWithValues: CallApp.allCases.map { ($0, AccessibilityCallUI(app: $0)) })
    private lazy var coordinator = makeCoordinator()
    private lazy var hotKey = HotKey { [weak self] in self?.toggle() }
    private lazy var preferencesWindow = PreferencesWindow(
        useShortcut: { [weak self] in self?.use($0) ?? false },
        recordingChanged: { [weak self] in self?.recordingChanged($0) })
    private lazy var permissionWindow = PermissionWindow()
    private var statusMenu: StatusMenu?
    private var history: [String] = []
    private var refreshLoop: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = StatusMenu(
            toggle: { [weak self] in self?.toggle() },
            openPreferences: { [weak self] in self?.preferencesWindow.show() },
            copyDiagnostics: { [weak self] in self?.copyDiagnostics() },
            requestAccess: { [weak self] in self?.requestAccess(to: $0) })
        statusMenu = menu
        coordinator.onChange = { [weak menu] in menu?.show($0) }
        coordinator.onEvent = { [weak self] in self?.record($0) }
        menu.shortcutWorks = hotKey.register(Preferences.shortcut)

        watchForCallApps()
        NSApp.mainMenu = Self.makeMainMenu()

        let coordinator = coordinator
        let permissionWindow = permissionWindow
        refreshLoop = Task {
            while !Task.isCancelled {
                await coordinator.refresh()
                permissionWindow.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        refreshLoop?.cancel()
        hotKey.unregister()
        let coordinator = coordinator
        Task {
            await coordinator.shutDown()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func makeCoordinator() -> MuteCoordinator {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let activity = CoreAudioActivity()
        let teams = TeamsRemote(tokens: DefaultsTokenStore(), appVersion: version)
        return MuteCoordinator(
            mic: Microphone(inputs: CoreAudioInputs(), store: DefaultsRestorationStore()),
            controllers: CallApp.allCases.map { app in
                CallController(app: app, remote: app == .teams ? teams : nil, ui: interfaces[app]!, activity: activity)
            })
    }

    /// Never visible, but it makes ⌘W and ⌘Q work in the Preferences window.
    private static func makeMainMenu() -> NSMenu {
        let items = NSMenu()
        items.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        items.addItem(withTitle: "Quit Hush", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        let holder = NSMenuItem()
        holder.submenu = items
        let main = NSMenu()
        main.addItem(holder)
        return main
    }

    private func toggle() {
        let coordinator = coordinator
        Task { await coordinator.toggle() }
    }

    /// Returns false, and keeps the old shortcut, if macOS refuses the new one.
    private func use(_ combo: KeyCombo) -> Bool {
        guard hotKey.register(combo) else {
            statusMenu?.shortcutWorks = hotKey.register(Preferences.shortcut)
            return false
        }
        Preferences.shortcut = combo
        statusMenu?.shortcutWorks = true
        return true
    }

    /// Pressing the current shortcut while recording a new one should record it, not mute.
    private func recordingChanged(_ isRecording: Bool) {
        if isRecording {
            hotKey.unregister()
        } else {
            statusMenu?.shortcutWorks = hotKey.register(Preferences.shortcut)
        }
    }

    private func watchForCallApps() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(self, selector: #selector(callAppChanged), name: name, object: nil)
        }
    }

    @objc private func callAppChanged(_ notification: Notification) {
        let changed = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        guard let id = changed?.bundleIdentifier, CallApp.allCases.contains(where: { $0.owns(bundleID: id) }) else { return }
        let coordinator = coordinator
        Task { await coordinator.refresh() }
    }

    /// Kept in memory only, and only shared through Copy Diagnostics.
    private func record(_ event: String) {
        history.append("\(Date().formatted(date: .omitted, time: .standard)) \(event)")
        history = history.suffix(40)
    }

    private func requestAccess(to app: CallApp) {
        if AccessibilityAccess.needsManualGrant {
            permissionWindow.show(for: app)
        } else {
            AccessibilityAccess.request(for: app)
        }
    }

    private func copyDiagnostics() {
        let interfaces = interfaces
        Task {
            var lines = ["Hush diagnostics", ProcessInfo.processInfo.operatingSystemVersionString, "", "Microphones:"]
            lines += CoreAudioInputs().devices().map {
                "  \($0.name): mute \($0.muted.map(String.init) ?? "unsupported"), "
                    + "volume \($0.volume.map { String($0) } ?? "unsupported"), active \($0.isActive)"
            }
            for app in CallApp.allCases {
                let use = CoreAudioActivity().use(by: app)
                lines += ["", "\(app.displayName): recording \(use.recording), playing \(use.playing)"]
                lines += await interfaces[app]!.diagnose().map { "  " + $0 }
            }
            lines += ["", "Recent changes:"] + history.map { "  " + $0 }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        }
    }
}
