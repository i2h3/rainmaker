// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A hint that something changed on the server, delivered by ``Server/events(_:)``.
///
/// Every case is a hint to re-fetch and never a payload, so a client consumes ``Server/events(_:)`` the same way whichever transport is active.
/// Over the `notify_push` WebSocket a hint means that something changed. A hint from polling comes from a timer without any request to the server, so it only means that something may have changed, and the same is true for the hints at ``ServerEventOptions/backstopPollInterval``.
/// A client reacts to an event by re-fetching the relevant state itself, for example calling ``Server/notifications()`` in response to ``notifications``.
///
/// The enum is marked as nonexhaustive, so a later minor version can add cases, and a switch in another package needs `@unknown default`.
///
@nonexhaustive
public enum ServerEvent: Sendable, Equatable {
    ///
    /// The stream connected or reconnected, so every subscribed subject should be re-fetched to reconcile anything missed while offline.
    ///
    /// This is emitted once when the subscription starts (unless disabled via ``ServerEventOptions/emitConnectedOnStart``) and again after each successful WebSocket (re)connection.
    ///
    case connected

    ///
    /// The notifications queued for the user changed, retrievable via ``Server/notifications()``.
    ///
    case notifications

    ///
    /// The user's files changed.
    ///
    /// When the change arrived over the WebSocket and the server reported the affected file identifiers, `ids` carries them; otherwise it is `nil`, including for every poll tick.
    ///
    case files(ids: [Int]?)

    ///
    /// The user's activity stream changed, retrievable via ``Server/activities(filter:since:limit:sort:previews:objectType:objectId:)``.
    ///
    case activities

    ///
    /// A push type Rainmaker does not model natively, forwarded verbatim for future or third-party subjects.
    ///
    /// `type` is the leading token of the WebSocket frame and `body` is the remainder when the frame carried one.
    ///
    case custom(type: String, body: String?)
}
