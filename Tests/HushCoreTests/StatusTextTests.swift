import Testing
@testable import HushCore

@Suite struct StatusTextTests {
    @Test func neverClaimsMutedWithoutTheAppSayingSo() {
        let unknown = CallSnapshot(inCall: true, mute: .unknown)
        for outcome in [nil, .confirmed, .unconfirmed, .needsPermission, .failed] as [MuteOutcome?] {
            #expect(StatusText.call(unknown, outcome: outcome) != "muted")
        }
        #expect(StatusText.call(CallSnapshot(inCall: true, mute: .muted), outcome: nil) == "muted")
        #expect(StatusText.app(.notOpen, call: .idle, outcome: nil) == "not open")
        #expect(StatusText.app(.connected, call: .idle, outcome: nil) == "connected, no call")
        #expect(StatusText.app(.connected, call: CallSnapshot(inCall: true, mute: .live), outcome: nil) == "not muted")
    }

    @Test func micProblemsNameTheDevice() {
        #expect(StatusText.micProblem("iPhone", muted: true).contains("iPhone"))
        #expect(StatusText.micProblem("iPhone", muted: false).contains("still muted"))
    }
}
