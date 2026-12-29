import AppKit
import Foundation
import HushCore

public protocol TokenStore: Sendable {
    func load() -> String?
    func save(_ token: String)
}

public final class DefaultsTokenStore: TokenStore, @unchecked Sendable {
    // UserDefaults is thread-safe.
    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    public func load() -> String? { defaults.string(forKey: "teamsToken") }
    public func save(_ token: String) { defaults.set(token, forKey: "teamsToken") }
}

/// Client for the local WebSocket API in the Teams desktop app.
///
/// Microsoft announced the retirement of this API for 2026, and administrators can turn it off,
/// so a failed connection is normal: callers fall back to the mute button.
public actor TeamsRemote: RemoteControl {
    private let port: Int
    private let tokens: any TokenStore
    private let appVersion: String
    private let retryInterval: Duration
    private let isTeamsRunning: @Sendable () -> Bool
    private let session = URLSession(configuration: .ephemeral)

    private var socket: URLSessionWebSocketTask?
    /// Set by the first message, because a socket task exists before anything has answered.
    private var hasAnswered = false
    private var meeting: TeamsProtocol.MeetingState?
    private var nextAttempt = ContinuousClock.now
    private var requestID = 0

    public init(
        port: Int = 8124, tokens: any TokenStore, appVersion: String, retryInterval: Duration = .seconds(10),
        isTeamsRunning: @escaping @Sendable () -> Bool = {
            !NSRunningApplication.runningApplications(withBundleIdentifier: CallApp.teams.bundleID).isEmpty
        }
    ) {
        self.port = port
        self.tokens = tokens
        self.appVersion = appVersion
        self.retryInterval = retryInterval
        self.isTeamsRunning = isTeamsRunning
    }

    public func isConnected() -> Bool {
        connectIfNeeded()
        return hasAnswered
    }

    public func snapshot() -> CallSnapshot? {
        connectIfNeeded()
        guard let meeting, let inMeeting = meeting.isInMeeting else { return nil }
        let mute: MuteState = meeting.isMuted.map { $0 ? .muted : .live } ?? .unknown
        return CallSnapshot(inCall: inMeeting, mute: mute)
    }

    public func setMuted(_ muted: Bool) async -> Bool {
        guard let socket else { return false }
        if meeting?.isMuted == muted { return true }
        requestID += 1
        // On first use Teams shows its own prompt asking the user to allow Hush.
        guard let command = try? TeamsProtocol.command(muted: muted, requestID: requestID),
              (try? await socket.send(.string(command))) != nil else { return false }
        for _ in 0..<30 {
            if meeting?.isMuted == muted { return true }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return false
    }

    private func connectIfNeeded() {
        // Without Teams running, some other program could be on this port and receive the token.
        guard socket == nil, ContinuousClock.now >= nextAttempt, isTeamsRunning() else { return }
        nextAttempt = .now + retryInterval
        let task = session.webSocketTask(
            with: TeamsProtocol.url(port: port, token: tokens.load(), appVersion: appVersion))
        socket = task
        task.resume()
        Task { await self.listen(to: task) }
    }

    private func listen(to task: URLSessionWebSocketTask) async {
        while let message = try? await task.receive() {
            guard case .string(let text) = message, let decoded = TeamsProtocol.decode(text) else { continue }
            hasAnswered = true
            if let token = decoded.tokenRefresh { tokens.save(token) }
            if let update = decoded.meetingUpdate?.meetingState {
                meeting = TeamsProtocol.MeetingState(
                    isMuted: update.isMuted ?? meeting?.isMuted,
                    isInMeeting: update.isInMeeting ?? meeting?.isInMeeting)
            }
        }
        task.cancel()
        if socket === task {
            socket = nil
            hasAnswered = false
            meeting = nil
        }
    }
}
