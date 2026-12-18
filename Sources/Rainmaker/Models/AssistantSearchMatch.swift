// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A chat session of Nextcloud Assistant with messages matching a search, as ``Server/searchAssistantMessages(_:)`` finds it.
///
/// The server only names the session, so a client shows the match through the ``AssistantSession`` with the same ``AssistantSession/id`` from ``Server/assistantSessions()``.
///
public struct AssistantSearchMatch: Model, Decodable, Hashable {
    ///
    /// The ``AssistantSession/id`` of the session the matching messages belong to.
    ///
    public let sessionId: Int

    ///
    /// How many messages of the session match.
    ///
    public let messageCount: Int

    ///
    /// The ``AssistantMessage/id`` of the newest matching message, for example to scroll to it.
    ///
    public let newestMessageId: Int

    ///
    /// The keys of a match object as the server sends it.
    ///
    private enum CodingKeys: String, CodingKey {
        case sessionId = "session_id"
        case messageCount = "count"
        case newestMessageId = "last_match_id"
    }

    ///
    /// Create a match value, for example to stand in for a server in tests.
    ///
    public init(sessionId: Int, messageCount: Int, newestMessageId: Int) {
        self.sessionId = sessionId
        self.messageCount = messageCount
        self.newestMessageId = newestMessageId
    }
}
