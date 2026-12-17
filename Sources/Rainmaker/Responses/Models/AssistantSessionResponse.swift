// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// The answer to creating an Assistant chat session, which wraps the new session in an object without the OCS envelope.
///
struct AssistantSessionResponse: Decodable {
    ///
    /// The created session.
    ///
    let session: AssistantSession
}
