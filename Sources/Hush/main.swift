import AppKit

let bundleID = Bundle.main.bundleIdentifier
let others = bundleID.map(NSRunningApplication.runningApplications(withBundleIdentifier:)) ?? []
// Two copies would fight over the shortcut and the microphone.
if others.contains(where: { $0 != .current }) { exit(0) }

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
