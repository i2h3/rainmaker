// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A message of a Nextcloud Talk conversation, as the conversation listing or the chat reports it.
///
/// Every ``Conversation`` listed through ``Server/conversations()`` carries one as its ``Conversation/lastMessage``, unless the server leaves the field out, which it does when nothing has been sent in the conversation yet or the account may not see the message, for example behind a lobby or in a sensitive conversation. It is what a client shows as the one-line preview under a conversation's name, which is why ``message`` keeps the `{placeholder}` markers the server puts where a mention or a shared file belongs and ``messageParameters`` carries what each marker stands for.
/// The latest messages of a conversation are loaded as values of this type through ``Server/messages(ofConversation:limit:)``.
///
/// The ``Conversation/lastMessage`` of a federated conversation, one hosted on another server, is taken by this server from its cached copy of the remote message, which carries no ``id`` and no ``reactions``; both are `nil` there.
///
/// The server sends more about a message than is modeled here, such as `deleted`, `isReplyable`, `referenceId`, `expirationTimestamp`, `markdown` and `threadId`; those fields stay ignored.
///
/// A message is usually decoded from a server's response as part of a ``Conversation``, but ``init(id:actorType:actorId:actorDisplayName:timestamp:message:messageType:systemMessage:messageParameters:reactions:)`` creates one from its individual values, for example to stand in for a server's response in the tests of a downstream project.
///
public struct ChatMessage: Model, Hashable, Identifiable, CustomStringConvertible, CustomDebugStringConvertible, Decodable {
    ///
    /// The server-assigned identifier of the message, unique per conversation.
    ///
    /// This is `nil` for the ``Conversation/lastMessage`` of a federated conversation, which the server takes from its cached copy of the remote message and which carries no identifier.
    ///
    public let id: Int?

    ///
    /// What kind of actor sent the message, e.g. `"users"`, `"guests"` or `"bots"`.
    ///
    /// This is the server's own vocabulary, kept as a plain string because the kinds are the Talk app's implementation detail rather than a closed set.
    ///
    public let actorType: String

    ///
    /// The identifier of the actor who sent the message, e.g. `"admin"` for a user.
    ///
    public let actorId: String

    ///
    /// The name to present for the actor who sent the message, which is empty when the server has none, for example for a deleted account or a system message nobody caused.
    ///
    public let actorDisplayName: String

    ///
    /// The moment the message was sent.
    ///
    /// This corresponds to the server's `timestamp` field, a number of whole seconds since the Unix epoch in the UTC time zone.
    /// The conversion happens in ``init(from:)`` rather than through a decoder's date strategy, so that this type decodes correctly no matter which `JSONDecoder` a downstream project passes it to.
    ///
    public let timestamp: Date

    ///
    /// The text of the message, with `{placeholder}` markers where rich parameters belong, e.g. `{mention-user1}` for a mention or `{file}` for a shared file.
    ///
    /// A file shared with a caption has the caption as its text instead of the marker, while ``messageParameters`` still carries the file under `file`.
    ///
    /// The markers are resolved through ``messageParameters``, keyed by the placeholder's name. The text of a system message is localized to the account's language.
    ///
    public let message: String

    ///
    /// The rich parameters of the message, keyed by the placeholder they resolve, which is empty for a plain message.
    ///
    /// This corresponds to the server's `messageParameters` field, which the server sends as an empty JSON array rather than an empty object when a message has no parameters; both shapes decode as an empty dictionary here.
    ///
    public let messageParameters: [String: Parameter]

    ///
    /// The kind of message, such as `"comment"` for a plain message, `"comment_deleted"` for a deleted one, `"system"` for a system message, `"command"` for a slash command, and `"voice-message"`, `"record-audio"` or `"record-video"` for a recording.
    ///
    /// Together with ``systemMessage`` this is what tells a system or deleted message apart from a plain one without parsing ``message``.
    ///
    public let messageType: String

    ///
    /// What a system message announces, e.g. ``SystemMessage/conversationCreated``, which is `nil` for every other message.
    ///
    /// This corresponds to the server's `systemMessage` field, which the server sends as an empty string for every other message.
    ///
    public let systemMessage: SystemMessage?

    ///
    /// The reactions to the message, keyed by emoji with the number of participants who reacted as the value, which is empty when nobody reacted.
    ///
    /// This is `nil` for the ``Conversation/lastMessage`` of a federated conversation, which the server takes from its cached copy of the remote message and which carries no reactions. A local server always sends the field, as `{}` when there are none.
    ///
    public let reactions: [String: Int]?

    ///
    /// Whether the message was deleted, in which case ``message`` is a localized placeholder rather than the original text.
    ///
    /// This is derived from ``messageType`` rather than decoded, because the server marks a deleted message as `"comment_deleted"` and sends a separate `deleted` flag this type does not model. Deriving it works for the ``Conversation/lastMessage`` of a federated conversation as well, which carries the type but not the flag.
    ///
    public var isDeleted: Bool {
        messageType == "comment_deleted"
    }

    ///
    /// A rich parameter of a ``ChatMessage``, standing for one `{placeholder}` marker in its ``ChatMessage/message``.
    ///
    /// For a mention the placeholder is, for example, `{mention-user1}` and this is the mentioned user; for a shared file it is `{file}` and this is the file. What exactly a parameter carries beyond ``name`` depends on its kind, so only the name a preview needs is modeled and the rest stays ignored.
    ///
    public struct Parameter: Model, Hashable, Decodable {
        ///
        /// The display name the placeholder resolves to, e.g. the mentioned user's name or the shared file's name.
        ///
        public let name: String

        ///
        /// Create a parameter from its display name, for example to stand in for a server's response in the tests of a downstream project.
        ///
        public init(name: String) {
            self.name = name
        }
    }

    ///
    /// Create a message from its individual values, for example to stand in for a server's response in the tests of a downstream project.
    ///
    /// The defaults are what the server sends for an ordinary message of a local conversation which nobody reacted to.
    ///
    /// - Parameters:
    ///     - id: The server-assigned identifier, see ``id``. Pass `nil` for the ``Conversation/lastMessage`` of a federated conversation.
    ///     - actorType: The kind of actor who sent it, see ``actorType``.
    ///     - actorId: The identifier of the actor, see ``actorId``.
    ///     - actorDisplayName: The name to present for the actor, see ``actorDisplayName``.
    ///     - timestamp: The moment it was sent, see ``timestamp``.
    ///     - message: The text with its placeholder markers, see ``message``.
    ///     - messageType: The kind of message, see ``messageType``. Defaults to `"comment"`.
    ///     - systemMessage: What a system message announces, see ``systemMessage``. Defaults to `nil`.
    ///     - messageParameters: The parameters resolving the markers, see ``messageParameters``. Defaults to none.
    ///     - reactions: The reactions to the message, see ``reactions``. Defaults to an empty dictionary, which is what a local server sends when nobody reacted; pass `nil` for the ``Conversation/lastMessage`` of a federated conversation.
    ///
    public init(id: Int?, actorType: String, actorId: String, actorDisplayName: String, timestamp: Date, message: String, messageType: String = "comment", systemMessage: SystemMessage? = nil, messageParameters: [String: Parameter] = [:], reactions: [String: Int]? = [:]) {
        self.id = id
        self.actorType = actorType
        self.actorId = actorId
        self.actorDisplayName = actorDisplayName
        self.timestamp = timestamp
        self.message = message
        self.messageType = messageType
        self.systemMessage = systemMessage
        self.messageParameters = messageParameters
        self.reactions = reactions
    }

    ///
    /// The keys a message is decoded from, which are the names the server sends.
    ///
    /// Like ``Conversation``, this type needs no separate set of encoding keys: no property is renamed here, so the synthesized `Encodable` conformance already encodes under the property names.
    ///
    private enum CodingKeys: String, CodingKey {
        case id
        case actorType
        case actorId
        case actorDisplayName
        case timestamp
        case message
        case messageParameters
        case messageType
        case systemMessage
        case reactions
    }

    // MARK: - Decodable

    ///
    /// Decode a message from the server's payload.
    ///
    /// Every modeled field but ``id``, ``messageParameters``, ``reactions`` and ``systemMessage`` is required: the listing endpoint sends all of them for every message. The ``Conversation/lastMessage`` of a federated conversation is taken from the server's cached copy of the remote message, which carries neither ``id`` nor ``reactions``, so both fall back to `nil`. So does ``systemMessage``, because the encoded form of a message which is not a system message leaves it out, while ``messageParameters`` falls back to an empty dictionary. Whatever else the payload carries is ignored, which is what lets one client read the conversations of servers running different releases of the Talk app.
    ///
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decodeIfPresent(Int.self, forKey: .id)
        actorType = try container.decode(String.self, forKey: .actorType)
        actorId = try container.decode(String.self, forKey: .actorId)
        actorDisplayName = try container.decode(String.self, forKey: .actorDisplayName)
        message = try container.decode(String.self, forKey: .message)
        messageType = try container.decode(String.self, forKey: .messageType)

        // Talk sends an empty string for a message which is not a system message.
        let announcement = try container.decodeIfPresent(SystemMessage.self, forKey: .systemMessage)
        systemMessage = announcement == .custom("") ? nil : announcement

        // When nobody reacted, a server forwarding the messages of a conversation hosted on another one sends an empty JSON array rather than an empty object, which a dictionary does not decode from, so that shape becomes an empty dictionary.
        let hasEmptyReactions = (try? container.decode([Int].self, forKey: .reactions))?.isEmpty == true
        reactions = try hasEmptyReactions ? [:] : container.decodeIfPresent([String: Int].self, forKey: .reactions)

        // Decoding into a `TimeInterval` rather than an integer avoids the trap an out of range value would cause on the platforms where `Int` is only 32 bits wide.
        let secondsSince1970 = try container.decode(TimeInterval.self, forKey: .timestamp)
        timestamp = Date(timeIntervalSince1970: secondsSince1970)

        // Talk sends an empty parameter set as an empty JSON array rather than an empty object, which a dictionary does not decode from, so that shape becomes an empty dictionary.
        messageParameters = (try? container.decode([String: Parameter].self, forKey: .messageParameters)) ?? [:]
    }

    // MARK: - CustomStringConvertible

    ///
    /// Implementation for `CustomStringConvertible` conformance to have a concise and human-readable textual representation of a message.
    ///
    public var description: String {
        message
    }

    // MARK: - CustomDebugStringConvertible

    ///
    /// Implementation for `CustomDebugStringConvertible` conformance to have a concise and human-readable textual representation of a message.
    ///
    public var debugDescription: String {
        if let id {
            return "#\(id): \(message)"
        }

        return message
    }
}
