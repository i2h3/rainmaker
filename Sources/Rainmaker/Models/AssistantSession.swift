// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A chat session of Nextcloud Assistant, which holds one conversation between the user and Assistant, as ``Server/assistantSessions()`` lists it.
///
/// > Warning: The title can change at any time. Assistant's web interface replaces it when the first message of the session is sent there and lets the user edit it, and the server itself gives a title to an untitled session whose first message is a voice message. Identify a session by its ``id``, never by its ``title``.
///
public struct AssistantSession: Model, Decodable, Hashable, Identifiable {
    ///
    /// The identifier of the session, which every message call takes.
    ///
    public let id: Int

    ///
    /// The title of the session, or `nil` when it has none. The server stores at most 256 characters, and a request with a longer title can fail.
    ///
    public let title: String?

    ///
    /// When the session was created, or `nil` when the server does not know.
    ///
    public let creation: Date?

    ///
    /// Whether Assistant carries insights from this session into all other sessions of the user.
    ///
    public let isRemembered: Bool

    ///
    /// The keys of a session object, of which only those modeled here are read.
    ///
    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case creation = "timestamp"
        case isRemembered = "is_remembered"
    }

    ///
    /// Create a session value, for example to stand in for a server in tests.
    ///
    public init(id: Int, title: String? = nil, creation: Date? = nil, isRemembered: Bool = false) {
        self.id = id
        self.title = title
        self.creation = creation
        self.isRemembered = isRemembered
    }

    ///
    /// Decode a session object, whose creation moment the server sends in seconds since 1970.
    ///
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        creation = try container.decodeIfPresent(Int.self, forKey: .creation).map { Date(timeIntervalSince1970: TimeInterval($0)) }
        isRemembered = try container.decodeIfPresent(Bool.self, forKey: .isRemembered) ?? false
    }
}
