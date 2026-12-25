// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// This is the JSON response as returned by the server for `GET /ocs/v2.php/core/getapppassword-onetime`.
///
/// This is a data transfer object covering the OCS envelope and the app password ``Server/exchangeOneTimeToken()`` returns.
///
struct OneTimeAppPasswordResponse: Decodable {
    ///
    /// The OCS envelope wrapping the status of the request and the app password.
    ///
    struct OCS: Decodable {
        ///
        /// The status of the OCS request, which ``Server/exchangeOneTimeToken()`` checks before it reads ``OCS/data``.
        ///
        struct Meta: Decodable {
            ///
            /// The textual status, which is `"ok"` for a successful request.
            ///
            let status: String

            ///
            /// The numeric OCS status code, which is reported in the error when ``status`` is not `"ok"`.
            ///
            let statuscode: Int

            ///
            /// The optional message explaining a failure, which is reported in the error when ``status`` is not `"ok"`.
            ///
            let message: String?
        }

        ///
        /// The app password the one-time token was exchanged for.
        ///
        struct Data: Decodable {
            ///
            /// The permanent app password the server created for this client.
            ///
            let apppassword: String
        }

        ///
        /// The status of the request.
        ///
        let meta: Meta

        ///
        /// The app password.
        ///
        let data: Data
    }

    ///
    /// The OCS envelope, which is the only top-level key of the response.
    ///
    let ocs: OCS
}
