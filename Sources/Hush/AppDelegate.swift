import AppKit
import HushCore
import HushSystem

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let interfaces = Dictionary(uniqueKeysWithValues: CallApp.allCases.map { ($0, AccessibilityCallUI(app: $0)) })
    private lazy var coordinator = makeCoordinator()
    private lazy var hotKey = HotKey { [weak self] in self?.toggle() }
    private var statusMenu: StatusMenu?
    private var refreshLoop: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = StatusMenu(
            toggle: { [weak self] in self?.toggle() },
            changeShortcut: { [weak self] in self?.changeShortcut() },
            copyDiagnostics: { [weak self] in self?.copyDiagnostics() })
        statusMenu = menu
        coordinator.onChange = { [weak menu] in menu?.show($0) }
        menu.shortcutWorks = hotKey.register(Preferences.shortcut)

        let coordinator = coordinator
        refreshLoop = Task {
            while !Task.isCancelled {
                await coordinator.refresh()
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

    private func toggle() {
        let coordinator = coordinator
        Task { await coordinator.toggle() }
    }

    private func changeShortcut() {
        // Otherwise pressing the current shortcut would mute instead of being recorded.
        hotKey.unregister()
        if let combo = ShortcutRecorder.run(current: Preferences.shortcut) {
            if hotKey.register(combo) {
                Preferences.shortcut = combo
                statusMenu?.shortcutWorks = true
                return
            }
            let alert = NSAlert()
            alert.messageText = "macOS did not accept \(combo.description)"
            alert.informativeText = "Another app may be using it. Your previous shortcut is still set."
            alert.runModal()
        }
        statusMenu?.shortcutWorks = hotKey.register(Preferences.shortcut)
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
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
        }
    }
}
