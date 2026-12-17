// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// The plain JSON answers of Assistant's endpoints which schedule an answer and report on it.
///
struct AssistantGenerationResponse: Decodable {
    ///
    /// The answer to scheduling an answer, which names the task generating it.
    ///
    struct Scheduled: Decodable {
        ///
        /// The identifier of the task processing task generating the answer.
        ///
        let taskId: Int
    }

    ///
    /// The `417` answer while the task is scheduled or running.
    ///
    struct Pending: Decodable {
        ///
        /// Whether no worker picked the task up in the expected time.
        ///
        let slowPickup: Bool?

        ///
        /// The keys the server uses.
        ///
        private enum CodingKeys: String, CodingKey {
            case slowPickup = "slow_pickup"
        }
    }

    ///
    /// The `400` answer when the task failed or was cancelled.
    ///
    struct Failure: Decodable {
        ///
        /// A message for the user, if the server provides one.
        ///
        let userFacingErrorMessage: String?
    }
}
