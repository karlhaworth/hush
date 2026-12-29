import Foundation
import HushCore
import Testing
@testable import HushSystem

/// Briefly mutes the real microphones, so it only runs when asked: HUSH_LIVE_TESTS=1 ./scripts/test.sh
@Suite(.enabled(if: ProcessInfo.processInfo.environment["HUSH_LIVE_TESTS"] == "1"))
struct LiveMicrophoneTests {
    @Test func mutesAndRestoresRealDevices() async throws {
        let name = "hush-live-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let inputs = CoreAudioInputs()
        let before = inputs.devices()
        let mutable = before.filter { $0.muted == false }
        try #require(!mutable.isEmpty, "No unmuted input device with a mute switch")

        let mic = Microphone(inputs: inputs, store: DefaultsRestorationStore(defaults: defaults))
        _ = await mic.mute()
        // Undo the mute behind Hush's back, as a call app might. It has to hold.
        for device in mutable { inputs.setMuted(false, uid: device.uid) }
        #expect(await settles(mutable, muted: false))
        #expect(await mic.refresh().isMuted)
        #expect(await settles(mutable, muted: true))
        _ = await mic.unmute()
        #expect(await settles(mutable, muted: false))
        let after = inputs.devices()

        for device in mutable {
            #expect(after.first { $0.uid == device.uid }?.volume == device.volume)
        }
    }

    /// Some drivers apply changes a moment after they are requested.
    private func settles(_ devices: [InputDevice], muted: Bool) async -> Bool {
        for _ in 0..<100 {
            let now = CoreAudioInputs().devices()
            if devices.allSatisfy({ device in now.first { $0.uid == device.uid }?.muted == muted }) { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }
}
