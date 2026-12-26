// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A value in the input or output of a ``ProcessingTask``, keyed by the slot names its ``TaskType`` lists.
///
/// Text slots hold strings, number slots and file slots hold numbers, a file being given by its identifier, and list slots hold arrays of those.
///
/// The enum is marked as nonexhaustive, so a later minor version can add cases, and a switch in another package needs `@unknown default`.
///
@nonexhaustive
public enum TaskValue: Codable, Hashable, Sendable {
    ///
    /// A text, such as the prompt of a chat or the transcript of a recording.
    ///
    case string(String)

    ///
    /// A number, which is also how a file is given: by its identifier.
    ///
    case number(Double)

    ///
    /// A list of values, such as the history of a chat.
    ///
    case array([TaskValue])

    ///
    /// The text, or `nil` when the value is no text.
    ///
    public var stringValue: String? {
        if case let .string(value) = self {
            return value
        }

        return nil
    }

    ///
    /// The number as an integer, such as the identifier of a file, or `nil` when the value is no whole number.
    ///
    public var intValue: Int? {
        if case let .number(value) = self, let integer = Int(exactly: value) {
            return integer
        }

        return nil
    }

    ///
    /// Decode a value from a string, a number or an array of those.
    ///
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()

        if let string = try? container.decode(String.self) {
            self = .string(string)
        } else if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else {
            self = try .array(container.decode([TaskValue].self))
        }
    }

    ///
    /// Encode the value as a string, a number or an array, writing whole numbers without a fraction so the server reads a file identifier as an integer.
    ///
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()

        switch self {
            case let .string(value):
                try container.encode(value)
            case let .number(value):
                if let integer = Int(exactly: value) {
                    try container.encode(integer)
                } else {
                    try container.encode(value)
                }
            case let .array(values):
                try container.encode(values)
        }
    }
}
