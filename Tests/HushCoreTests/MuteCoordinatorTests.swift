import Testing
@testable import HushCore

actor FakeMic: MicrophoneControlling {
    var muted = false
    let problems: [String]
    init(problems: [String] = []) { self.problems = problems }
    func mute() -> MicStatus { muted = true; return refresh() }
    func unmute() -> MicStatus { muted = false; return refresh() }
    func refresh() -> MicStatus { MicStatus(isMuted: muted, problems: muted ? problems : []) }
}

actor FakeCall: CallControlling {
    nonisolated let app: CallApp
    var call: CallSnapshot
    let outcome: MuteOutcome
    private(set) var requests: [Bool] = []
    init(_ app: CallApp, _ call: CallSnapshot, outcome: MuteOutcome = .confirmed) {
        self.app = app; self.call = call; self.outcome = outcome
    }
    var link = AppConnection.notOpen
    func connect(_ new: AppConnection) { link = new }
    func connection() -> AppConnection { link }
    func snapshot() -> CallSnapshot { call }
    func change(_ new: CallSnapshot) { call = new }
    func setMuted(_ muted: Bool) async -> MuteOutcome {
        requests.append(muted)
        await Task.yield()
        if outcome == .confirmed { call.mute = muted ? .muted : .live }
        return outcome
    }
}

@MainActor @Suite struct MuteCoordinatorTests {
    let live = CallSnapshot(inCall: true, mute: .live)
    let muted = CallSnapshot(inCall: true, mute: .muted)
    let unreadable = CallSnapshot(inCall: true, mute: .unknown)

    @Test func mutesAndUnmutesMicAndCallTogether() async {
        let mic = FakeMic(), teams = FakeCall(.teams, live), slack = FakeCall(.slack, .idle)
        let sut = MuteCoordinator(mic: mic, controllers: [teams, slack])
        await sut.toggle()
        #expect(sut.status.isMuted)
        #expect(await mic.muted)
        #expect(await teams.call == muted)
        #expect(await slack.requests.isEmpty)
        await sut.toggle()
        #expect(!sut.status.isMuted)
        #expect(await !mic.muted)
        #expect(await teams.call == live)
    }

    @Test func noticesAnAppOpeningAndClosing() async {
        let slack = FakeCall(.slack, .idle)
        let sut = MuteCoordinator(mic: FakeMic(), controllers: [slack])
        await sut.refresh()
        #expect(sut.status.connections[.slack] == .notOpen)
        await slack.connect(.connected)
        await sut.refresh()
        #expect(sut.status.connections[.slack] == .connected)
        await sut.toggle()
        #expect(sut.status.connections[.slack] == .connected)
        #expect(sut.status.indicator == .muted)
        await slack.connect(.notOpen)
        await sut.refresh()
        #expect(sut.status.connections[.slack] == .notOpen)
    }

    @Test func worksOutsideACall() async {
        let mic = FakeMic()
        let sut = MuteCoordinator(mic: mic, controllers: [FakeCall(.slack, .idle)])
        await sut.toggle()
        #expect(sut.status.isMuted)
        #expect(await mic.muted)
    }

    @Test func firstPressUnmutesACallMutedByHand() async {
        let teams = FakeCall(.teams, muted)
        let sut = MuteCoordinator(mic: FakeMic(), controllers: [teams])
        await sut.refresh()
        #expect(sut.status.isMuted)
        await sut.toggle()
        #expect(await teams.requests == [false])
        #expect(!sut.status.isMuted)
    }

    @Test func leavesACallMutedThatTheUserMuted() async {
        let teams = FakeCall(.teams, live), slack = FakeCall(.slack, muted)
        let sut = MuteCoordinator(mic: FakeMic(), controllers: [teams, slack])
        await sut.toggle()
        await sut.toggle()
        #expect(await teams.call == live)
        #expect(await slack.call == muted)
    }

    @Test func micFollowsAnUnmuteClickedInTheApp() async {
        let mic = FakeMic(), teams = FakeCall(.teams, live)
        let sut = MuteCoordinator(mic: mic, controllers: [teams])
        await sut.toggle()
        await teams.change(live)
        await sut.refresh()
        await sut.refresh()
        #expect(await !mic.muted)
        #expect(!sut.status.isMuted)
    }

    @Test func oneOddReadingDoesNotOpenTheMic() async {
        let mic = FakeMic(), teams = FakeCall(.teams, live)
        let sut = MuteCoordinator(mic: mic, controllers: [teams])
        await sut.toggle()
        for odd in [live, unreadable, live, muted, live] {
            await teams.change(odd)
            await sut.refresh()
            #expect(await mic.muted)
        }
    }

    @Test func staysMutedForAsLongAsNobodyUnmutes() async {
        let mic = FakeMic(), teams = FakeCall(.teams, live)
        let sut = MuteCoordinator(mic: mic, controllers: [teams])
        await sut.toggle()
        for _ in 0..<100 { await sut.refresh() }
        #expect(await mic.muted)
        #expect(sut.status.isMuted)
        #expect(await teams.requests == [true])
    }

    @Test func explainsEachChange() async {
        var events: [String] = []
        let sut = MuteCoordinator(mic: FakeMic(), controllers: [FakeCall(.teams, live)])
        sut.onEvent = { events.append($0) }
        await sut.toggle()
        await sut.toggle()
        #expect(events == ["muted by Hush, Microsoft Teams confirmed", "unmuted by Hush, Microsoft Teams confirmed"])
    }

    @Test func mutesACallJoinedWhileMuted() async {
        let teams = FakeCall(.teams, .idle)
        let sut = MuteCoordinator(mic: FakeMic(), controllers: [teams])
        await sut.toggle()
        await teams.change(live)
        await sut.refresh()
        #expect(await teams.call == muted)
        #expect(sut.status.isMuted)
    }

    @Test func rapidPressesEndInTheLastRequestedState() async {
        let mic = FakeMic(), teams = FakeCall(.teams, live)
        let sut = MuteCoordinator(mic: mic, controllers: [teams])
        async let first: Void = sut.toggle()
        async let second: Void = sut.toggle()
        async let third: Void = sut.toggle()
        _ = await (first, second, third)
        #expect(sut.status.isMuted)
        #expect(await mic.muted)
        #expect(await teams.call == muted)
    }

    @Test func warnsWhenAMicStaysAudible() async {
        let sut = MuteCoordinator(mic: FakeMic(problems: ["USB"]), controllers: [])
        await sut.toggle()
        #expect(sut.status.micProblems == ["USB"])
        #expect(sut.status.indicator == .warning)
    }

    @Test func leavesAnUnreadableCallItDidNotMute() async {
        let slack = FakeCall(.slack, .idle, outcome: .unconfirmed)
        let sut = MuteCoordinator(mic: FakeMic(), controllers: [slack])
        await sut.toggle()
        await slack.change(unreadable)
        await sut.toggle()
        #expect(await slack.requests.isEmpty)
    }

    @Test func givesTheMicBackOnQuit() async {
        let mic = FakeMic()
        let sut = MuteCoordinator(mic: mic, controllers: [])
        await sut.toggle()
        await sut.shutDown()
        #expect(await !mic.muted)
    }
}
