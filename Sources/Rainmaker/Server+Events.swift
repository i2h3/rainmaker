// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

public extension Server {
    ///
    /// Observe server-side changes, preferring the `notify_push` WebSocket when the server advertises it and falling back to polling otherwise.
    ///
    /// With the default ``ServerEventTransport/automatic`` transport of ``ServerEventOptions/transport``, the transport is chosen from the server's ``PushNotifications`` capability and switched transparently on connection loss, so the returned stream is uninterrupted regardless of which transport is active. Every ``ServerEvent`` is a hint to re-fetch the relevant state (for example calling ``notifications()`` in response to ``ServerEvent/notifications``), never a payload, which is what makes the WebSocket and polling interchangeable to the consumer.
    ///
    /// The automatic transport polls for about ten minutes, or for one ``ServerEventOptions/pollInterval`` when that is longer, and then looks at the capabilities again in these cases:
    ///
    /// - The capabilities cannot be retrieved, for example because there is no connection when the stream starts.
    /// - The server does not advertise `notify_push` for any requested subject, or only at an unencrypted address although the account uses `https`.
    /// - The WebSocket rejects the credentials three times in a row.
    /// - Three WebSocket connections in a row end before they authenticated, for example because a proxy does not forward WebSocket upgrades or because the credentials are not answered within a minute.
    ///
    /// When the polling at ``ServerEventOptions/pollInterval`` is turned off, it waits for ten minutes instead.
    ///
    /// On watchOS the automatic transport always polls, because the system only grants WebSocket connections in narrow circumstances.
    ///
    /// In an executable linked for macOS 13 or older, as `swift build` links one for a package which supports such a system, `URLSession` does not report the end of a WebSocket this library closed. When the credentials or a ping are not answered there, the stream therefore neither reconnects nor falls back to polling, and the subjects the server pushes are only covered by the hints at ``ServerEventOptions/backstopPollInterval``.
    ///
    /// The ``ServerEventTransport/polling`` transport only polls at ``ServerEventOptions/pollInterval``: it never requests the capabilities and never opens a WebSocket, so the stream itself sends no requests at all.
    ///
    /// Credentials are required, because the WebSocket handshake and what a consumer retrieves in response to the hints belong to an account. A stream created without credentials finishes by throwing ``RainmakerError/credentialsRequired``.
    /// With the automatic transport on platforms other than watchOS, credentials the server rejects end the stream by throwing ``RainmakerError/unexpectedStatus(code:)`` with `401`, so the client can prompt for re-authentication. The stream notices them when it looks at the capabilities: at its start, after a WebSocket connection ended and after a period of polling.
    /// Many releases of Nextcloud do not report refused credentials of an account with two-factor authentication there, see ``capabilities()``, so the stream goes on for such an account and only the requests the consumer makes notice them.
    /// Polling alone leaves noticing them to the requests the consumer makes in response to the hints. Transient network failures are handled internally by reconnecting and are never surfaced.
    ///
    /// The stream ends when the task which iterates it is cancelled. Leaving the loop ends it only when nothing else holds the stream, so a stream kept in a property goes on until it is released.
    ///
    /// - Parameters:
    ///     - options: Which subjects to observe, over which transport and at which cadences. See ``ServerEventOptions``.
    ///
    /// - Returns: A stream of ``ServerEvent`` hints.
    ///
    func events(_ options: ServerEventOptions) -> AsyncThrowingStream<ServerEvent, Error> {
        logger.debug("Starting server event stream...")

        return AsyncThrowingStream { continuation in
            guard user != nil, password != nil else {
                continuation.finish(throwing: RainmakerError.credentialsRequired)
                return
            }

            let coordinator = ServerEventCoordinator(server: self, options: options, logger: logger)
            let task = Task {
                await coordinator.run(into: continuation)
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    ///
    /// A convenience wrapper over ``events(_:)`` for the common case of observing a few subjects at a custom polling interval.
    ///
    /// - Parameters:
    ///     - subjects: The subjects to observe. Defaults to all of them.
    ///     - pollInterval: The polling interval in seconds used when the WebSocket is unavailable. Defaults to 30.
    ///
    /// - Returns: The stream of ``ServerEvent`` values, identical to calling ``events(_:)`` with a matching ``ServerEventOptions``, and therefore with the ``ServerEventTransport/automatic`` transport.
    ///
    func events(_ subjects: Set<ServerSubject> = Set(ServerSubject.allCases), pollInterval: TimeInterval = 30) -> AsyncThrowingStream<ServerEvent, Error> {
        events(ServerEventOptions(subjects: subjects, pollInterval: pollInterval))
    }
}
