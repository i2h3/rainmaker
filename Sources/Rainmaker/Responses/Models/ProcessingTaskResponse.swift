// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// The OCS response of scheduling or retrieving a task processing task.
///
struct ProcessingTaskResponse: Decodable {
    ///
    /// The OCS envelope of the response.
    ///
    struct OCS: Decodable {
        ///
        /// The payload, which wraps the task.
        ///
        struct Payload: Decodable {
            ///
            /// The task.
            ///
            let task: ProcessingTask
        }

        ///
        /// The payload.
        ///
        let data: Payload
    }

    ///
    /// The OCS envelope.
    ///
    let ocs: OCS
}
