import AppKit
import HushCore
import HushSystem

/// Stays beside System Settings while the user grants access, and reports when it works.
@MainActor
final class PermissionWindow {
    let window: NSPanel
    private let steps = NSTextField(wrappingLabelWithString: "")
    private let result = NSTextField(labelWithString: "")
    private var app: CallApp?

    init() {
        window = NSPanel(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.level = .floating

        let settings = NSButton(title: "Open System Settings", target: self, action: #selector(openSettings))
        settings.keyEquivalent = "\r"
        let finder = NSButton(title: "Show Hush in Finder", target: self, action: #selector(showInFinder))
        result.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        let content = NSStackView(views: [steps, NSStackView(views: [settings, finder]), result])
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 14
        content.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        steps.widthAnchor.constraint(equalToConstant: 420).isActive = true
        window.contentView = content
    }

    func show(for app: CallApp) {
        prepare(for: app)
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func prepare(for app: CallApp) {
        self.app = app
        window.title = "Allow Hush to Mute \(app.displayName)"
        steps.stringValue = PermissionGuide.steps(for: app).enumerated()
            .map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n\n")
        update(isGranted: false)
        window.setContentSize(window.contentView!.fittingSize)
    }

    /// Call regularly. Does nothing while the window is closed.
    func refresh() {
        guard window.isVisible, let app else { return }
        update(isGranted: AccessibilityAccess.isGranted(for: app))
    }

    private func update(isGranted: Bool) {
        guard let app else { return }
        result.stringValue = isGranted
            ? "✓ Done. Hush can control \(app.displayName). You can close this window."
            : "Waiting for access to \(app.displayName)…"
        result.textColor = isGranted ? .systemGreen : .secondaryLabelColor
    }

    @objc private func openSettings() { NSWorkspace.shared.open(AccessibilityAccess.settingsPage) }
    @objc private func showInFinder() { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
}
