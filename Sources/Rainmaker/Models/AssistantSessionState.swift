// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// What an ``AssistantSession`` waits for, as ``Server/assistantSessionState(_:)`` reports it.
///
public struct AssistantSessionState: Hashable, Sendable {
    ///
    /// The identifier of the task which generates an answer at the moment, for ``Server/assistantReply(forTask:inSession:)``, or `nil` when the server knows of none.
    ///
    /// The server only finds the task of an answer to typed text. The answer to a voice message is missing here, so a client keeps the identifier ``Server/requestAssistantReply(inSession:)`` returned for it.
    ///
    public let replyTaskId: Int?

    ///
    /// The actions Context Agent waits for the user to confirm, empty when none wait.
    ///
    /// While ``replyTaskId`` is set, these are the actions the running answer already confirms or rejects, because the server replaces them only when it stores that answer. They wait for the user again when the answer fails.
    ///
    public let pendingActions: [AssistantAction]

    ///
    /// Create a state, for example to stand in for a server in tests or previews.
    ///
    public init(replyTaskId: Int? = nil, pendingActions: [AssistantAction] = []) {
        self.replyTaskId = replyTaskId
        self.pendingActions = pendingActions
    }
}
