import AppKit
import ApplicationServices
import HushCore

/// The user's permission for Hush to control a call app.
/// From macOS 27.3 this is granted per app. Before that it is all or nothing.
public enum AccessibilityAccess {
    public static func isGranted(for app: CallApp) -> Bool {
        isGranted(bundleIDs: targets(of: app))
    }

    static func isGranted(bundleIDs: [String]) -> Bool {
        check(bundleIDs: bundleIDs, prompt: false)
    }

    /// Shows the system's permission request.
    public static func request(for app: CallApp) {
        _ = check(bundleIDs: targets(of: app), prompt: true)
    }

    public static func isInstalled(_ app: CallApp) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) != nil
    }

    /// The app plus any running helpers, because Teams may draw its meeting window in a helper.
    private static func targets(of app: CallApp) -> [String] {
        let helpers = NSWorkspace.shared.runningApplications
            .compactMap(\.bundleIdentifier)
            .filter { app.owns(bundleID: $0) }
        return Array(Set(helpers + [app.bundleID])).sorted()
    }

    private static func check(bundleIDs: [String], prompt: Bool) -> Bool {
        // The literal is the value of kAXTrustedCheckOptionPrompt, which Swift 6 sees as an unsafe global.
        var options: [String: Any] = ["AXTrustedCheckOptionPrompt": prompt]
        if #available(macOS 27.3, *) {
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String] = bundleIDs
        }
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }
}
