import Testing
@testable import HushCore

@Suite struct StatusTextTests {
    @Test func neverClaimsMutedWithoutTheAppSayingSo() {
        let unknown = CallSnapshot(inCall: true, mute: .unknown)
        for outcome in [nil, .confirmed, .unconfirmed, .needsPermission, .failed] as [MuteOutcome?] {
            #expect(StatusText.call(unknown, outcome: outcome) != "muted")
        }
        #expect(StatusText.call(CallSnapshot(inCall: true, mute: .muted), outcome: nil) == "muted")
        #expect(StatusText.call(nil, outcome: nil) == "no call")
    }

    @Test func micProblemsNameTheDevice() {
        #expect(StatusText.micProblem("iPhone", muted: true).contains("iPhone"))
        #expect(StatusText.micProblem("iPhone", muted: false).contains("still muted"))
    }
}
