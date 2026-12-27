// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A task of the server's AI task processing, as ``Server/scheduleTask(ofType:input:appId:customId:includeWatermark:)`` schedules it and ``Server/task(_:)`` reports on it.
///
/// The name avoids a clash with Swift's own `Task`.
///
public struct ProcessingTask: Model, Decodable, Hashable, Identifiable {
    ///
    /// The identifier of the task.
    ///
    public let id: Int

    ///
    /// The ``TaskType/id`` of the task's type.
    ///
    public let type: String

    ///
    /// Where the task stands.
    ///
    public let status: ProcessingTaskStatus

    ///
    /// The identifier of the app the task was scheduled for.
    ///
    public let appId: String

    ///
    /// The identifier the scheduling client gave the task, or `nil` when it gave none.
    ///
    public let customId: String?

    ///
    /// The input of the task, keyed by the slot names its ``TaskType`` lists, including the defaults the server filled in.
    ///
    public let input: [String: TaskValue]

    ///
    /// The output of the task, keyed by the slot names its ``TaskType`` lists, or `nil` while there is none.
    ///
    /// It is complete only once the ``status`` is ``ProcessingTaskStatus/successful``. From Nextcloud 35 on, a task which still runs can already hold the beginning of it, for example one which generates an answer of Nextcloud Assistant.
    ///
    public let output: [String: TaskValue]?

    ///
    /// How far the task has come, from 0 to 1, or `nil` when the provider does not tell.
    ///
    public let progress: Double?

    ///
    /// When the task was scheduled.
    ///
    public let scheduling: Date?

    ///
    /// When the task ended, or `nil` while it has not.
    ///
    public let end: Date?

    ///
    /// A message for the user about a failure, or `nil` when the server provides none.
    ///
    public let userFacingErrorMessage: String?

    ///
    /// The keys the server uses.
    ///
    private enum CodingKeys: String, CodingKey {
        case id
        case type
        case status
        case appId
        case customId
        case input
        case output
        case progress
        case scheduling = "scheduledAt"
        case end = "endedAt"
        case userFacingErrorMessage
    }

    ///
    /// Create a task value, for example to stand in for a server in tests.
    ///
    public init(id: Int, type: String, status: ProcessingTaskStatus, appId: String, customId: String? = nil, input: [String: TaskValue] = [:], output: [String: TaskValue]? = nil, progress: Double? = nil, scheduling: Date? = nil, end: Date? = nil, userFacingErrorMessage: String? = nil) {
        self.id = id
        self.type = type
        self.status = status
        self.appId = appId
        self.customId = customId
        self.input = input
        self.output = output
        self.progress = progress
        self.scheduling = scheduling
        self.end = end
        self.userFacingErrorMessage = userFacingErrorMessage
    }

    ///
    /// Decode a task as the server sends it, with moments in seconds since 1970, an empty custom identifier meaning none, and an empty input or output sent as an empty list.
    ///
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        type = try container.decode(String.self, forKey: .type)
        status = try container.decode(ProcessingTaskStatus.self, forKey: .status)
        appId = try container.decode(String.self, forKey: .appId)

        let customId = try container.decodeIfPresent(String.self, forKey: .customId)
        self.customId = customId?.isEmpty == true ? nil : customId

        input = (try? container.decodeIfPresent([String: TaskValue].self, forKey: .input)) ?? [:]
        output = try? container.decodeIfPresent([String: TaskValue].self, forKey: .output)
        progress = try container.decodeIfPresent(Double.self, forKey: .progress)
        scheduling = try container.decodeIfPresent(Int.self, forKey: .scheduling).map { Date(timeIntervalSince1970: TimeInterval($0)) }
        end = try container.decodeIfPresent(Int.self, forKey: .end).map { Date(timeIntervalSince1970: TimeInterval($0)) }
        userFacingErrorMessage = try container.decodeIfPresent(String.self, forKey: .userFacingErrorMessage)
    }
}
