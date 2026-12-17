// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// The body ``Server/createAssistantSession(title:)`` and ``Server/updateAssistantSession(_:title:isRemembered:)`` send, leaving out what is `nil`.
///
struct AssistantSessionRequest: Encodable {
    ///
    /// The title to give the session.
    ///
    let title: String?

    ///
    /// Whether Assistant carries insights from the session into all other sessions.
    ///
    let isRemembered: Bool?

    ///
    /// The keys the server expects.
    ///
    private enum CodingKeys: String, CodingKey {
        case title
        case isRemembered = "is_remembered"
    }
}
