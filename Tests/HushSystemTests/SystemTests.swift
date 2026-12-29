import AppKit
import Foundation
import HushCore
import Testing
@testable import HushSystem

/// These only read from the machine, so running the tests never mutes anything.
@Suite struct SystemTests {
    @Test func inputDevicesHaveUniqueIdentifiers() {
        let devices = CoreAudioInputs().devices()
        #expect(Set(devices.map(\.uid)).count == devices.count)
        #expect(devices.allSatisfy { $0.volume.map { (0...1).contains($0) } ?? true })
    }

    @Test func restorationsSurviveARelaunch() throws {
        let name = "hush-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let saved: [String: Restoration] = ["a": .muteSwitch, "b": .volume(0.4)]
        DefaultsRestorationStore(defaults: defaults).save(saved)
        #expect(DefaultsRestorationStore(defaults: defaults).load() == saved)
    }

    @Test(arguments: CallApp.allCases)
    func connectionMatchesWhatIsReallyOpen(app: CallApp) async {
        let connection = await AccessibilityCallUI(app: app).connection()
        let isOpen = !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty
        #expect((connection == .notOpen || connection == .notInstalled) == !isOpen)
        #expect((connection == .notInstalled) == !AccessibilityAccess.isInstalled(app))
    }

    @Test func diagnosticsLeaveOutMessages() {
        #expect(AccessibilityCallUI.isWorthReporting("Unmute mic"))
        #expect(!AccessibilityCallUI.isWorthReporting("Lunch at noon?"))
        #expect(!AccessibilityCallUI.isWorthReporting("Can you mute yourself please, there is a lot of noise"))
    }

    @MainActor @Test func hotKeyRegistersAndCanBeReplaced() {
        // An unlikely combination, so the test can't take a shortcut that is in use.
        let combo = KeyCombo(keyCode: 80, key: "F19", modifiers: [.control, .option, .shift, .command])
        let hotKey = HotKey {}
        #expect(hotKey.register(combo))
        #expect(hotKey.register(combo))
        hotKey.unregister()
    }
}
