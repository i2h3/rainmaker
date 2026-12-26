// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// What an ``AssistantAttachment`` holds.
///
/// The enum is marked as nonexhaustive, so a later minor version can add cases, and a switch in another package needs `@unknown default`.
///
@nonexhaustive
public enum AssistantAttachmentType: Codable, Hashable, Sendable {
    ///
    /// A recording: the voice message of the user, or the spoken answer of Assistant.
    ///
    case audio

    ///
    /// Any other file, such as a document the user attached or a file Assistant produced.
    ///
    case file

    ///
    /// A kind of attachment this library does not know, carrying the server's name for it.
    ///
    case other(String)

    ///
    /// The name the server uses for the kind of attachment.
    ///
    public var rawValue: String {
        switch self {
            case .audio:
                "Audio"
            case .file:
                "File"
            case let .other(name):
                name
        }
    }

    ///
    /// Create the kind of attachment the server names `rawValue`.
    ///
    public init(rawValue: String) {
        switch rawValue {
            case "Audio":
                self = .audio
            case "File":
                self = .file
            default:
                self = .other(rawValue)
        }
    }

    ///
    /// Decode the kind of attachment from the server's name for it.
    ///
    public init(from decoder: any Decoder) throws {
        try self.init(rawValue: decoder.singleValueContainer().decode(String.self))
    }

    ///
    /// Encode the kind of attachment as the server's name for it.
    ///
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
