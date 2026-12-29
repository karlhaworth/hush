import Foundation
import Testing
@testable import HushCore

@Suite struct MuteLabelTests {
    @Test(arguments: ["Mute mic", "Mute mic (⌘⇧M)", "Mute mic ⌘ ⇧ M", "mute microphone", " Mute  yourself "])
    func liveLabels(label: String) {
        #expect(MuteLabel.state(of: label, in: .slack) == .live)
        #expect(MuteLabel.state(of: label, in: .teams) == .live)
    }

    @Test(arguments: ["Unmute mic", "Unmute (⌘⇧M)", "Unmute microphone"])
    func mutedLabels(label: String) {
        #expect(MuteLabel.state(of: label, in: .teams) == .muted)
    }

    @Test(arguments: ["Mute channel", "Mute notifications", "Mute all", "Unmute conversation", "Mute Dana", "", "⌘", "Muted"])
    func unrelatedLabels(label: String) {
        #expect(MuteLabel.state(of: label, in: .teams) == nil)
        #expect(MuteLabel.state(of: label, in: .slack) == nil)
    }

    @Test func bareMuteIsOnlyTrustedInTeams() {
        #expect(MuteLabel.state(of: "Mute", in: .teams) == .live)
        #expect(MuteLabel.state(of: "Mute", in: .slack) == nil)
    }
}

@Suite struct TeamsProtocolTests {
    @Test func decodesAMeetingUpdateWithUnknownFields() {
        let text = #"{"meetingUpdate":{"meetingState":{"isMuted":true,"isInMeeting":true,"new":1},"meetingPermissions":{"canPair":true}}}"#
        let state = TeamsProtocol.decode(text)?.meetingUpdate?.meetingState
        #expect(state?.isMuted == true)
        #expect(state?.isInMeeting == true)
    }

    @Test func decodesATokenAndRejectsGarbage() {
        #expect(TeamsProtocol.decode(#"{"tokenRefresh":"abc"}"#)?.tokenRefresh == "abc")
        #expect(TeamsProtocol.decode("not json") == nil)
    }

    @Test func commandsAreExplicitNotToggles() throws {
        #expect(try TeamsProtocol.command(muted: true, requestID: 7) == #"{"action":"mute","parameters":{},"requestId":7}"#)
        #expect(try TeamsProtocol.command(muted: false, requestID: 8).contains(#""unmute""#))
    }

    @Test func urlCarriesTheTokenOnlyWhenPaired() {
        #expect(TeamsProtocol.url(token: "t0k", appVersion: "1").query()?.contains("token=t0k") == true)
        #expect(TeamsProtocol.url(token: nil, appVersion: "1").query()?.contains("token") == false)
    }
}

@Suite struct CallAppAndKeyComboTests {
    @Test func helpersBelongToTheirApp() {
        #expect(CallApp.slack.owns(bundleID: "com.tinyspeck.slackmacgap.helper"))
        #expect(!CallApp.slack.owns(bundleID: "com.tinyspeck.slackmacgapfake"))
        #expect(!CallApp.teams.owns(bundleID: "com.tinyspeck.slackmacgap"))
    }

    @Test func combosDescribeAndValidateThemselves() {
        #expect(KeyCombo.standard.description == "⌃⌥M")
        #expect(KeyCombo.standard.isAllowed)
        #expect(!KeyCombo(keyCode: 46, key: "M", modifiers: [.shift]).isAllowed)
        #expect(KeyCombo(keyCode: 105, key: "F13", modifiers: []).isAllowed)
        #expect(!KeyCombo(keyCode: 49, key: "Space", modifiers: [.command, .shift]).isAllowed)
    }
}
