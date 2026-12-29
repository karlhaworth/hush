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
        let during = inputs.devices()
        _ = await mic.unmute()
        let after = inputs.devices()

        for device in mutable {
            #expect(during.first { $0.uid == device.uid }?.muted == true)
            #expect(after.first { $0.uid == device.uid }?.muted == false)
            #expect(after.first { $0.uid == device.uid }?.volume == device.volume)
        }
    }
}
