// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A file attached to an ``AssistantMessage``, such as the recording of a voice message or the spoken answer of Assistant.
///
/// To send a voice message, upload the recording and attach it as ``AssistantAttachmentType/audio`` with the identifier the upload returned.
///
public struct AssistantAttachment: Codable, Hashable, Sendable {
    ///
    /// What the attachment holds.
    ///
    public let type: AssistantAttachmentType

    ///
    /// The identifier of the file on the server.
    ///
    public let fileId: Int

    ///
    /// The task which produced the file, when that is not the task which produced the message, as for the speech Assistant generates for an answer in a separate task. It is `nil` for the attachments of the user's messages and for files produced by the message's own task, ``AssistantMessage/taskId``.
    ///
    public let taskId: Int?

    ///
    /// The keys the server uses.
    ///
    private enum CodingKeys: String, CodingKey {
        case type
        case fileId = "file_id"
        case taskId = "ocp_task_id"
    }

    ///
    /// Create an attachment, for example to send a voice message after uploading its recording.
    ///
    public init(type: AssistantAttachmentType, fileId: Int, taskId: Int? = nil) {
        self.type = type
        self.fileId = fileId
        self.taskId = taskId
    }
}
