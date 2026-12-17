// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// The body ``Server/sendAssistantMessage(_:attachments:toSession:)`` sends.
///
struct AssistantMessageRequest: Encodable {
    ///
    /// The ``AssistantSession/id`` of the session the message goes into.
    ///
    let sessionId: Int

    ///
    /// Who wrote the message, which is always ``AssistantRole/human`` for a client.
    ///
    let role: AssistantRole

    ///
    /// The text of the message.
    ///
    let content: String

    ///
    /// The files attached to the message.
    ///
    let attachments: [AssistantAttachment]
}
