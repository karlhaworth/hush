import AppKit
import ApplicationServices
import HushCore

/// The user's permission for Hush to control a call app.
/// From macOS 27.3 this is granted per app. Before that it is all or nothing.
public enum AccessibilityAccess {
    public static func isGranted(for app: CallApp) -> Bool {
        isGranted(bundleIDs: [app.bundleID])
    }

    /// From macOS 27.3 a permission request shows nothing, so the user has to add Hush by hand.
    public static var needsManualGrant: Bool {
        if #available(macOS 27.3, *) { true } else { false }
    }

    /// Titled "System & App Protection Override" from macOS 27.3, and "Accessibility" before.
    public static let settingsPage =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!

    static func isGranted(bundleIDs: [String]) -> Bool {
        check(bundleIDs: bundleIDs, prompt: false)
    }

    /// Shows the system's permission request. Has no effect when `needsManualGrant` is true.
    public static func request(for app: CallApp) {
        _ = check(bundleIDs: [app.bundleID], prompt: true)
    }

    public static func isInstalled(_ app: CallApp) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) != nil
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
