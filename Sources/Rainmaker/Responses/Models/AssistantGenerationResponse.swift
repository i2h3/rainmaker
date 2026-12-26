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
    /// The part of the state of a session which tells what it waits for.
    ///
    struct SessionState: Decodable {
        ///
        /// The identifier of the task generating an answer to typed text, or `nil` when none runs.
        ///
        let messageTaskId: Int?

        ///
        /// The actions waiting for the user's confirmation, or `nil` when none wait.
        ///
        let sessionAgencyPendingActions: [AssistantAction]?
    }

    ///
    /// The part of a completed answer which names the actions waiting for the user's confirmation.
    ///
    struct PendingActions: Decodable {
        ///
        /// The actions, or `nil` when none wait.
        ///
        let sessionAgencyPendingActions: [AssistantAction]?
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
