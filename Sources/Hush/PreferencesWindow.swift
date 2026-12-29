import AppKit
import HushCore
import ServiceManagement

@MainActor
final class PreferencesWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    let shortcutField = ShortcutField(combo: Preferences.shortcut)
    let loginCheckbox = NSButton(checkboxWithTitle: "Start at Login", target: nil, action: nil)
    private let shortcutMessage = PreferencesWindow.note()
    private let loginMessage = PreferencesWindow.note()

    init(useShortcut: @escaping (KeyCombo) -> Bool, recordingChanged: @escaping (Bool) -> Void) {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 190), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        super.init()
        window.title = "Hush Preferences"
        window.isReleasedWhenClosed = false
        window.delegate = self

        shortcutField.onRecord = useShortcut
        shortcutField.onRecordingChange = recordingChanged
        shortcutField.onMessage = { [weak self] in self?.shortcutMessage.stringValue = $0 }
        loginCheckbox.target = self
        loginCheckbox.action = #selector(loginClicked)

        let reset = NSButton(title: "Use Default", target: self, action: #selector(resetShortcut))
        let row = NSStackView(views: [NSTextField(labelWithString: "Mute shortcut:"), shortcutField, reset])
        let content = NSStackView(views: [row, shortcutMessage, loginCheckbox, loginMessage])
        content.orientation = .vertical
        content.alignment = .leading
        content.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        content.setCustomSpacing(16, after: shortcutMessage)
        shortcutField.widthAnchor.constraint(equalToConstant: 140).isActive = true
        for message in [shortcutMessage, loginMessage] {
            message.widthAnchor.constraint(equalToConstant: 360).isActive = true
        }
        window.contentView = content
        window.setContentSize(content.fittingSize)
        window.center()
    }

    func show() {
        shortcutField.combo = Preferences.shortcut
        updateLogin()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { shortcutField.stopRecording() }
    func windowDidResignKey(_ notification: Notification) { shortcutField.stopRecording() }
    // Coming back from System Settings, where login items can also be changed.
    func windowDidBecomeKey(_ notification: Notification) { updateLogin() }

    @objc private func resetShortcut() {
        shortcutField.stopRecording()
        if shortcutField.onRecord?(.standard) == true {
            shortcutField.combo = .standard
        } else {
            shortcutMessage.stringValue = "macOS did not accept \(KeyCombo.standard.description). Another app may be using it."
        }
    }

    @objc private func loginClicked() {
        do {
            if loginCheckbox.state == .on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            updateLogin()
        } catch {
            updateLogin()
            if SMAppService.mainApp.status != .requiresApproval {
                loginMessage.stringValue = error.localizedDescription
            }
        }
    }

    private func updateLogin() {
        let status = SMAppService.mainApp.status
        loginCheckbox.state = status == .enabled || status == .requiresApproval ? .on : .off
        loginMessage.stringValue = status == .requiresApproval
            ? "Turn on Hush in System Settings > General > Login Items to finish." : ""
    }

    private static func note() -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: "")
        field.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        field.textColor = .secondaryLabelColor
        return field
    }
}
