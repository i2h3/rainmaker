// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A message in a chat session of Nextcloud Assistant, written by the user or by Assistant.
///
/// A voice message of the user is sent with empty ``content`` and an ``AssistantAttachmentType/audio`` attachment. Once Assistant answered it, the server replaces the content with the transcript of the recording, and Assistant's answer carries the spoken answer as an audio attachment of its own.
///
public struct AssistantMessage: Model, Decodable, Hashable, Identifiable {
    ///
    /// The identifier of the message.
    ///
    public let id: Int

    ///
    /// The ``AssistantSession/id`` of the session the message belongs to.
    ///
    public let sessionId: Int

    ///
    /// Who wrote the message.
    ///
    public let role: AssistantRole

    ///
    /// The text of the message, which Assistant formats as Markdown.
    ///
    public let content: String

    ///
    /// When the message was written.
    ///
    public let creation: Date

    ///
    /// The task processing task which produced the message, or `nil` for the messages of the user.
    ///
    public let taskId: Int?

    ///
    /// The files attached to the message.
    ///
    public let attachments: [AssistantAttachment]

    ///
    /// The sources Assistant names for an answer, empty when there are none or they cannot be read.
    ///
    public let sources: [String]

    ///
    /// The reasoning Assistant reports for an answer, or `nil` when there is none.
    ///
    public let reasoning: String?

    ///
    /// The keys of a message object.
    ///
    private enum CodingKeys: String, CodingKey {
        case id
        case sessionId = "session_id"
        case role
        case content
        case creation = "timestamp"
        case taskId = "ocp_task_id"
        case attachments
        case sources
        case reasoning
    }

    ///
    /// Create a message value, for example to stand in for a server in tests or previews.
    ///
    public init(id: Int, sessionId: Int, role: AssistantRole, content: String, creation: Date, taskId: Int? = nil, attachments: [AssistantAttachment] = [], sources: [String] = [], reasoning: String? = nil) {
        self.id = id
        self.sessionId = sessionId
        self.role = role
        self.content = content
        self.creation = creation
        self.taskId = taskId
        self.attachments = attachments
        self.sources = sources
        self.reasoning = reasoning
    }

    ///
    /// Decode a message object as the server sends it.
    ///
    /// The server sends the creation moment in seconds since 1970, a missing task as `null` in some answers and as `0` in others, the sources as a JSON-encoded string, and an empty reasoning for answers without any.
    ///
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        sessionId = try container.decode(Int.self, forKey: .sessionId)
        role = try container.decode(AssistantRole.self, forKey: .role)
        content = try container.decodeIfPresent(String.self, forKey: .content) ?? ""
        creation = try Date(timeIntervalSince1970: TimeInterval(container.decode(Int.self, forKey: .creation)))

        let taskId = try container.decodeIfPresent(Int.self, forKey: .taskId)
        self.taskId = taskId == 0 ? nil : taskId

        attachments = try container.decodeIfPresent([AssistantAttachment].self, forKey: .attachments) ?? []

        let encodedSources = try container.decodeIfPresent(String.self, forKey: .sources) ?? "[]"
        sources = (try? JSONDecoder().decode([String].self, from: Data(encodedSources.utf8))) ?? []

        let reasoning = try container.decodeIfPresent(String.self, forKey: .reasoning)
        self.reasoning = reasoning?.isEmpty == true ? nil : reasoning
    }
}
