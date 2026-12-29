import AppKit
import ApplicationServices
import HushCore

/// Finds and presses a call app's mute button through macOS Accessibility.
public actor AccessibilityCallUI: CallUI {
    private struct Button {
        let element: AXUIElement
        let state: MuteState
    }

    private let app: CallApp
    private let maxElements = 6000
    private let searchBudget: Duration = .milliseconds(800)
    private var cached: AXUIElement?
    private var preparedPIDs: Set<pid_t> = []
    private var nextSearch = ContinuousClock.now

    public init(app: CallApp) { self.app = app }

    public func connection() -> AppConnection {
        guard let main = processes().first(where: { $0.bundleIdentifier == app.bundleID }) else {
            return AccessibilityAccess.isInstalled(app) ? .notOpen : .notInstalled
        }
        guard isAllowed(main) else { return .needsPermission }
        var role: CFTypeRef?
        switch AXUIElementCopyAttributeValue(root(of: main), kAXRoleAttribute as CFString, &role) {
        case .success: return .connected
        case .apiDisabled: return .needsPermission
        default: return .notResponding
        }
    }

    public func readButton(searchNow: Bool) -> ButtonReading {
        if let button = cachedButton() { return .found(button.state) }
        let processes = processes()
        let allowed = processes.filter { isAllowed($0) }
        guard !allowed.isEmpty else { return processes.isEmpty ? .notFound : .denied }

        // A full search is costly, so after a miss wait a little before the next one.
        guard searchNow || ContinuousClock.now >= nextSearch else { return .notFound }
        if let button = search(allowed) {
            cached = button.element
            return .found(button.state)
        }
        nextSearch = .now + .seconds(2)
        return allowed.count < processes.count ? .denied : .notFound
    }

    public func pressButton() -> Bool {
        guard let button = cachedButton() else { return false }
        return AXUIElementPerformAction(button.element, kAXPressAction as CFString) == .success
    }

    /// Lists controls whose label mentions muting, to help when an app update renames its button.
    /// Leaves out every other label, because those can contain private messages.
    public func diagnose() -> [String] {
        let processes = processes()
        if processes.isEmpty { return ["not running"] }
        var lines: [String] = []
        for process in processes {
            let name = process.bundleIdentifier ?? "?"
            guard isAllowed(process) else { lines.append("\(name): not permitted"); continue }
            var visited = 0
            var matches: [String] = []
            _ = walk(process, visited: &visited) { element, role in
                for label in labels(of: element) where Self.isWorthReporting(label) {
                    matches.append("  \(role): \(label)")
                }
                return false
            }
            lines.append("\(name): searched \(visited) elements")
            lines += matches
        }
        return lines
    }

    static func isWorthReporting(_ label: String) -> Bool {
        let text = label.lowercased()
        // Short only: a long label is more likely to be a message than a button.
        return label.count <= 40 && (text.contains("mute") || text.contains("microphone"))
    }

    // MARK: - Element access

    private static let buttonRoles: Set<String> = ["AXButton", "AXCheckBox", "AXSwitch", "AXToggle"]

    private func processes() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier.map(app.owns) ?? false }
    }

    private func isAllowed(_ process: NSRunningApplication) -> Bool {
        AccessibilityAccess.isGranted(bundleIDs: [process.bundleIdentifier ?? app.bundleID])
    }

    private func cachedButton() -> Button? {
        guard let element = cached else { return nil }
        guard let state = muteState(of: element) else {
            cached = nil
            return nil
        }
        return Button(element: element, state: state)
    }

    private func search(_ processes: [NSRunningApplication]) -> Button? {
        for process in processes {
            var visited = 0
            let match = walk(process, visited: &visited) { element, role in
                Self.buttonRoles.contains(role) && muteState(of: element) != nil
            }
            if let match, let state = muteState(of: match) { return Button(element: match, state: state) }
        }
        return nil
    }

    /// Breadth-first over the app's windows. Returns the first element that `visit` accepts, within limits.
    private func walk(
        _ process: NSRunningApplication, visited: inout Int, visit: (AXUIElement, String) -> Bool
    ) -> AXUIElement? {
        let root = root(of: process)
        let deadline = ContinuousClock.now + searchBudget
        var queue = elements(root, kAXWindowsAttribute)
        var next = 0
        while next < queue.count, visited < maxElements, ContinuousClock.now < deadline {
            let element = queue[next]
            next += 1
            visited += 1
            let role = attribute(element, kAXRoleAttribute) as? String ?? ""
            if visit(element, role) { return element }
            queue += elements(element, kAXChildrenAttribute)
        }
        return nil
    }

    private func root(of process: NSRunningApplication) -> AXUIElement {
        let pid = process.processIdentifier
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(root, 0.25)
        if !preparedPIDs.contains(pid),
           // Electron builds its accessibility tree only when asked. The tree appears shortly after.
           AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success {
            preparedPIDs.insert(pid)
        }
        return root
    }

    private func muteState(of element: AXUIElement) -> MuteState? {
        labels(of: element).lazy.compactMap { MuteLabel.state(of: $0, in: self.app) }.first
    }

    private func labels(of element: AXUIElement) -> [String] {
        [kAXDescriptionAttribute, kAXTitleAttribute, kAXHelpAttribute]
            .compactMap { attribute(element, $0) as? String }
            .filter { !$0.isEmpty }
    }

    private func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
        attribute(element, name) as? [AXUIElement] ?? []
    }

    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}
