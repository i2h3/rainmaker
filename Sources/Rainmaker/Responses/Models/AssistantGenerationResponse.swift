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
    /// The `417` answer while the task is scheduled or running, or when it succeeded but no message carries its output.
    ///
    struct Pending: Decodable {
        ///
        /// Whether no worker picked the task up in the expected time.
        ///
        let slowPickup: Bool?

        ///
        /// Where the task stands, as the number the server keeps for it: `1` when it is scheduled, `2` when it is running and `3` when it succeeded.
        ///
        let taskStatus: Int?

        ///
        /// The keys the server uses.
        ///
        private enum CodingKeys: String, CodingKey {
            case slowPickup = "slow_pickup"
            case taskStatus = "task_status"
        }
    }

    ///
    /// The part of the state of a session which tells what it waits for.
    ///
    /// A completed answer names the waiting actions in the same way and is read through this as well.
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
    /// The `400` answer when the task failed or was cancelled.
    ///
    struct Failure: Decodable {
        ///
        /// A message for the user, if the server provides one.
        ///
        let userFacingErrorMessage: String?
    }
}
