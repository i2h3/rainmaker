// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// This is the JSON response as returned by the server for `GET /ocs/v2.php/apps/spreed/api/v1/chat/{token}`.
///
/// This is a data transfer object covering the OCS envelope. The fixed-shape `data` array is decoded directly into public ``ChatMessage`` values for external callers.
///
struct ChatMessagesResponse: Decodable {
    struct OCS: Decodable {
        struct Meta: Decodable {
            let status: String
            let statuscode: Int
            let message: String?
        }

        let meta: Meta
        let data: [ChatMessage]
    }

    let ocs: OCS
}
