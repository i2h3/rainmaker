// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// The state of an answer Assistant was asked for with ``Server/requestAssistantReply(inSession:)``, as ``Server/assistantReply(forTask:inSession:)`` reports it.
///
/// The enum is marked as nonexhaustive, so a later minor version can add cases, and a switch in another package needs `@unknown default`.
///
@nonexhaustive
public enum AssistantReply: Hashable, Sendable {
    ///
    /// The answer is still being generated, or its task waits for a worker to pick it up.
    ///
    /// `slowPickup` tells whether the task had to wait for more than five minutes, or has been waiting that long so far. On a server without a dedicated background job worker that is the normal case.
    ///
    case pending(slowPickup: Bool)

    ///
    /// The answer is complete and stored in the session as this message.
    ///
    /// For a voice message, the server has by then also replaced the content of the user's message with the transcript, so a client showing it loads that message again.
    ///
    case completed(AssistantMessage)

    ///
    /// The answer stops to have the user confirm the actions Context Agent wants to perform, which ``Server/answerAssistantActions(confirming:inSession:)`` confirms or rejects; the message carries what Assistant said alongside, which is often nothing.
    ///
    case needsConfirmation(AssistantMessage, actions: [AssistantAction])

    ///
    /// Generating the answer failed or was cancelled, with a message for the user when the server provides one.
    ///
    /// The user's message stays in the session as it was, so asking for an answer again is possible.
    ///
    case failed(userFacingMessage: String?)
}
