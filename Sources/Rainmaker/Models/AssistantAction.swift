// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// An action Nextcloud Assistant wants to perform on the user's behalf and waits for the user to confirm, as Context Agent proposes it for anything that reaches beyond the user, takes something away or cannot be taken back.
///
/// ``AssistantReply/needsConfirmation(_:actions:)`` and ``AssistantSessionState/pendingActions`` report these, and ``Server/answerAssistantActions(confirming:inSession:)`` confirms or rejects all actions of a session at once.
///
public struct AssistantAction: Model, Decodable, Hashable, Identifiable {
    ///
    /// The identifier of the tool call behind the action, or the position of the action and its name when the server sends none, so that an action keeps its identifier each time it is read.
    ///
    public let id: String

    ///
    /// What the action does, translated into the user's language by the server where it knows the tool, such as "Send a message to a Talk conversation", and otherwise the tool's own name.
    ///
    public let name: String

    ///
    /// The name of the icon Assistant's web interface shows for the action, such as `Send`, or `nil` when the server names none.
    ///
    public let icon: String?

    ///
    /// The arguments of the tool call by name, with every value that is not a text given as its JSON, such as `["conversation_name": "Alice", "message": "Hello"]`.
    ///
    public let arguments: [String: String]

    ///
    /// The names of the ``arguments`` which are what the action sends or sets, such as the text of a message, which deserve to be shown in full.
    ///
    public let highlightedArguments: [String]

    ///
    /// What the items the action touches are called, by the kind of item, empty when the tool does not name them.
    ///
    public let labels: [String: [String]]

    ///
    /// Whether the action takes something away, such as deleting a file.
    ///
    public let isDestructive: Bool

    ///
    /// Whether the action can be taken back, such as `irreversible` for a sent message, or `nil` when the server does not tell.
    ///
    public let reversibility: String?

    ///
    /// How far the action reaches, such as `external` when it reaches other people, or `nil` when the server does not tell.
    ///
    public let impulseRadius: String?

    ///
    /// Whether the action cannot be taken back.
    ///
    public var isIrreversible: Bool {
        reversibility == "irreversible"
    }

    ///
    /// The keys the server uses.
    ///
    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case icon
        case arguments = "args"
        case highlightedArguments = "highlighted"
        case labels
        case isDestructive = "destructive"
        case reversibility
        case impulseRadius = "impulse_radius"
    }

    ///
    /// Create an action value, for example to stand in for a server in tests or previews.
    ///
    public init(id: String, name: String, icon: String? = nil, arguments: [String: String] = [:], highlightedArguments: [String] = [], labels: [String: [String]] = [:], isDestructive: Bool = false, reversibility: String? = nil, impulseRadius: String? = nil) {
        self.id = id
        self.name = name
        self.icon = icon
        self.arguments = arguments
        self.highlightedArguments = highlightedArguments
        self.labels = labels
        self.isDestructive = isDestructive
        self.reversibility = reversibility
        self.impulseRadius = impulseRadius
    }

    ///
    /// Decode an action as the server sends it, which leaves out every key it has nothing for.
    ///
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? "\(decoder.codingPath.last?.intValue ?? 0) \(name)"
        icon = try container.decodeIfPresent(String.self, forKey: .icon)
        arguments = try container.decodeIfPresent([String: AssistantActionArgument].self, forKey: .arguments)?.mapValues(\.text) ?? [:]
        highlightedArguments = (try? container.decodeIfPresent([String].self, forKey: .highlightedArguments)) ?? []
        labels = (try? container.decodeIfPresent([String: AssistantActionLabel].self, forKey: .labels))?.mapValues(\.texts) ?? [:]
        isDestructive = (try? container.decodeIfPresent(Bool.self, forKey: .isDestructive)) ?? false
        reversibility = try? container.decodeIfPresent(String.self, forKey: .reversibility)
        impulseRadius = try? container.decodeIfPresent(String.self, forKey: .impulseRadius)
    }

    ///
    /// Encode the action under the keys the server uses, such as `args` for ``arguments``, although no request of this library sends an action.
    ///
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(icon, forKey: .icon)
        try container.encode(arguments, forKey: .arguments)
        try container.encode(highlightedArguments, forKey: .highlightedArguments)
        try container.encode(labels, forKey: .labels)
        try container.encode(isDestructive, forKey: .isDestructive)
        try container.encodeIfPresent(reversibility, forKey: .reversibility)
        try container.encodeIfPresent(impulseRadius, forKey: .impulseRadius)
    }
}
