// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// Who wrote an ``AssistantMessage``: the user or Assistant.
///
/// The enum is marked as nonexhaustive, so a later minor version can add cases, and a switch in another package needs `@unknown default`.
///
@nonexhaustive
public enum AssistantRole: Codable, Hashable, Sendable {
    ///
    /// The user, which the server calls `human`.
    ///
    case human

    ///
    /// Nextcloud Assistant, which the server calls `assistant`.
    ///
    case assistant

    ///
    /// A role this library does not know, carrying the server's name for it.
    ///
    case other(String)

    ///
    /// The name the server uses for the role.
    ///
    public var rawValue: String {
        switch self {
            case .human:
                "human"
            case .assistant:
                "assistant"
            case let .other(name):
                name
        }
    }

    ///
    /// Create the role the server names `rawValue`.
    ///
    public init(rawValue: String) {
        switch rawValue {
            case "human":
                self = .human
            case "assistant":
                self = .assistant
            default:
                self = .other(rawValue)
        }
    }

    ///
    /// Decode the role from the server's name for it.
    ///
    public init(from decoder: any Decoder) throws {
        try self.init(rawValue: decoder.singleValueContainer().decode(String.self))
    }

    ///
    /// Encode the role as the server's name for it.
    ///
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
