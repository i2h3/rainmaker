// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
import os

///
/// One lifetime of a `notify_push` WebSocket connection: it authenticates, then maps incoming frames to ``ServerEvent`` values yielded into a stream until the connection ends.
///
/// It is a value type carrying only `Sendable` inputs it never mutates and therefore needs no isolation of its own; ``ServerEventCoordinator`` owns the reconnection state and decides when to open a new connection.
///
struct PushNotificationsConnection {
    ///
    /// Why a connection ended, so the coordinator can decide whether to reconnect, fall back to polling, or give up.
    ///
    enum Failure: Error {
        ///
        /// The server rejected authentication with an `err:` frame or an authentication timeout, carrying the server's message.
        ///
        case authenticationRejected(String)

        ///
        /// The connection dropped. `wasAuthenticated` is `true` when the drop happened after a successful handshake, which lets the coordinator reset its reconnection backoff.
        ///
        case disconnected(wasAuthenticated: Bool)
    }

    ///
    /// The connector vending the underlying channel.
    ///
    let webSocket: any WebSocketConnecting

    ///
    /// The request describing the `wss://` endpoint.
    ///
    let request: URLRequest

    ///
    /// The Nextcloud user name to authenticate as.
    ///
    let user: String

    ///
    /// The app password to authenticate with.
    ///
    let password: String

    ///
    /// The subjects whose frames should be forwarded; others are ignored.
    ///
    let subjects: Set<ServerSubject>

    ///
    /// Whether to opt into per-file identifiers via `listen notify_file_id`.
    ///
    let listenFileIDs: Bool

    ///
    /// The logger to record connection activity through.
    ///
    let logger: Logger

    ///
    /// How long to wait between liveness pings, matching the server's own 30 second ping interval by default.
    ///
    /// This is configurable so tests can exercise the ping loop without waiting for it.
    ///
    var pingInterval: TimeInterval = 30

    ///
    /// How long a liveness ping may wait for its pong before the connection is considered dead and closed, so ``ServerEventCoordinator`` reconnects where closing ends the session, see ``WebSocketChannel/cancel()``.
    ///
    /// The framework is known to sometimes never report a ping's outcome at all, which without this limit would silently end liveness checking for the rest of the connection.
    ///
    var pongTimeout: TimeInterval = 10

    ///
    /// How long the server may take to answer the credentials before the connection is closed, so ``ServerEventCoordinator`` reconnects where closing ends the session, see ``WebSocketChannel/cancel()``.
    ///
    /// Pings only start after that answer, so nothing else would end a connection to a server which accepts it and then stays silent.
    /// The limit only has to catch such a server and is therefore far above ``pongTimeout``, because one which is merely slow to check the credentials still delivers everything afterwards.
    ///
    var authenticationTimeout: TimeInterval = 60

    ///
    /// Open the connection, authenticate, and pump events into `continuation` until the connection ends.
    ///
    /// - Parameters:
    ///     - continuation: The stream continuation to yield ``ServerEvent`` values into, including ``ServerEvent/connected`` once authenticated.
    ///
    /// - Throws: A ``Failure`` describing why the connection ended.
    ///
    func open(into continuation: AsyncThrowingStream<ServerEvent, Error>.Continuation) async throws {
        logger.debug("Opening notify_push connection...")
        let channel = webSocket.channel(for: request)
        channel.resume()

        let logger = logger

        // Neither URLSession's send() nor its receive() observes task cancellation, so a cancelled subscription has to close the channel itself, during authentication as much as afterwards. That ends whichever of them is outstanding, with the exception ``WebSocketChannel/cancel()`` names.
        try await withTaskCancellationHandler {
            var authenticated = false

            do {
                try await channel.send(user)
                try await channel.send(password)
                try await authenticate(on: channel)
                authenticated = true
                logger.debug("notify_push connection authenticated")

                if listenFileIDs {
                    try await channel.send("listen notify_file_id")
                }

                continuation.yield(.connected)
                try await pump(channel: channel, into: continuation)

                // The pump only returns by throwing; reaching here means the read loop ended without error, which is still a disconnect.
                channel.cancel()
                throw Failure.disconnected(wasAuthenticated: true)
            } catch let failure as Failure {
                channel.cancel()
                throw failure
            } catch {
                channel.cancel()
                throw Failure.disconnected(wasAuthenticated: authenticated)
            }
        } onCancel: {
            logger.debug("Closing notify_push connection of a cancelled subscription")
            channel.cancel()
        }
    }

    ///
    /// Read frames until the server confirms authentication, throwing on rejection or when it takes longer than ``authenticationTimeout``.
    ///
    /// The credentials are sent before this limit starts, because sending them waits for the connection to be established.
    /// `URLSession` gives up on that by itself after a minute, while closing the channel meanwhile would leave the sending hanging where ``WebSocketChannel/cancel()`` does not end it.
    ///
    private func authenticate(on channel: any WebSocketChannel) async throws {
        // Only closing the channel can end the outstanding receive(), because it does not observe task cancellation.
        let deadline = Task { [authenticationTimeout] in
            try await Task.sleep(nanoseconds: UInt64(authenticationTimeout * 1_000_000_000))
            channel.cancel()
        }

        defer {
            deadline.cancel()
        }

        while true {
            let frame = try await channel.receive()

            guard case let .text(text) = frame else {
                continue
            }

            if text == "authenticated" {
                return
            }

            if text.hasPrefix("err: ") {
                throw Failure.authenticationRejected(String(text.dropFirst("err: ".count)))
            }

            if text == "Authentication timeout" {
                throw Failure.authenticationRejected(text)
            }

            // Any other frame before authentication is unexpected and ignored.
        }
    }

    ///
    /// Run the read loop and the liveness ping loop concurrently until either ends, which ends the connection and closes the channel.
    ///
    private func pump(channel: any WebSocketChannel, into continuation: AsyncThrowingStream<ServerEvent, Error>.Continuation) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            let subjects = subjects
            let logger = logger
            let pingInterval = pingInterval
            let pongTimeout = pongTimeout

            group.addTask {
                try await Self.read(from: channel, subjects: subjects, into: continuation, logger: logger)
            }

            group.addTask {
                try await Self.ping(on: channel, interval: pingInterval, timeout: pongTimeout)
            }

            // The first task to finish or throw ends the session and its outcome is surfaced. Closing the channel right away, rather than once the group has drained, is what ends the other task, because neither URLSession's receive() nor its pong handler observes task cancellation. Where closing does not end it either, see ``WebSocketChannel/cancel()``, the session hangs here. Cancelling first lets the ping the channel still has outstanding be told apart from a repeated report of one that already ended.
            defer {
                group.cancelAll()
                channel.cancel()
            }

            try await group.next()
        }
    }

    ///
    /// Continuously receive frames, mapping each to a ``ServerEvent`` and yielding it.
    ///
    private static func read(from channel: any WebSocketChannel, subjects: Set<ServerSubject>, into continuation: AsyncThrowingStream<ServerEvent, Error>.Continuation, logger: Logger) async throws {
        while true {
            let frame = try await channel.receive()

            guard case let .text(text) = frame else {
                continue
            }

            logger.debug("notify_push frame: \(text, privacy: .public)")

            if let event = event(forFrame: text, subjects: subjects) {
                continuation.yield(event)
            }
        }
    }

    ///
    /// Send a liveness ping on the given interval, throwing when the channel reports a pong as failed or none arrives within the given timeout.
    ///
    private static func ping(on channel: any WebSocketChannel, interval: TimeInterval, timeout: TimeInterval) async throws {
        while true {
            try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))

            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    try await channel.sendPing()
                }

                group.addTask {
                    // Cancellation must end this sleep with an error rather than fall through, or a ping answered in time would close the channel below.
                    try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))

                    // Closing the channel is what ends a ping which does not observe cancellation, since this group waits for it before it can report the timeout.
                    channel.cancel()
                    throw URLError(.timedOut)
                }

                // Whichever task ends first decides the ping, and the other one is cancelled.
                defer {
                    group.cancelAll()
                }

                try await group.next()
            }
        }
    }

    ///
    /// Map a `notify_push` text frame to the ``ServerEvent`` it signals, or `nil` when the frame concerns a subject that was not requested.
    ///
    /// Unrecognized frames are surfaced as ``ServerEvent/custom(type:body:)`` so third-party push types are not silently dropped.
    ///
    static func event(forFrame frame: String, subjects: Set<ServerSubject>) -> ServerEvent? {
        if frame == "notify_notification" {
            return subjects.contains(.notifications) ? .notifications : nil
        }

        if frame == "notify_activity" {
            return subjects.contains(.activities) ? .activities : nil
        }

        if frame == "notify_file" {
            return subjects.contains(.files) ? .files(ids: nil) : nil
        }

        if frame.hasPrefix("notify_file_id ") {
            guard subjects.contains(.files) else {
                return nil
            }

            let payload = String(frame.dropFirst("notify_file_id ".count))
            let ids = try? JSONDecoder().decode([Int].self, from: Data(payload.utf8))
            return .files(ids: ids)
        }

        // The pre-authentication acknowledgement can be ignored if it ever arrives here.
        if frame == "authenticated" || frame.isEmpty {
            return nil
        }

        let parts = frame.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
        let type = String(parts[0])
        let body = parts.count > 1 ? String(parts[1]) : nil
        return .custom(type: type, body: body)
    }
}
