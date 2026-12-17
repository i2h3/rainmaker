// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// The OCS response of uploading a file for Nextcloud Assistant, which ``Server/uploadAssistantFile(_:fileName:)-(URL,String?)`` maps to an ``AssistantUpload``.
///
struct AssistantUploadResponse: Decodable {
    ///
    /// The OCS envelope of the response.
    ///
    struct OCS: Decodable {
        ///
        /// The uploaded file.
        ///
        let data: AssistantUpload
    }

    ///
    /// The OCS envelope.
    ///
    let ocs: OCS
}
