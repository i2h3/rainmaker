// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// Any JSON value, which ``AssistantActionArgument`` decodes non-text arguments into to write them back as JSON.
///
indirect enum JSONValue: Codable {
    ///
    /// `null`.
    ///
    case null

    ///
    /// `true` or `false`.
    ///
    case bool(Bool)

    ///
    /// A number.
    ///
    case number(Double)

    ///
    /// A string.
    ///
    case string(String)

    ///
    /// An array.
    ///
    case array([JSONValue])

    ///
    /// An object.
    ///
    case object([String: JSONValue])

    ///
    /// Decode whatever JSON value is there.
    ///
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()

        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = try .object(container.decode([String: JSONValue].self))
        }
    }

    ///
    /// Encode the value as the JSON it was, writing whole numbers without a fraction.
    ///
    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()

        switch self {
            case .null:
                try container.encodeNil()
            case let .bool(value):
                try container.encode(value)
            case let .number(value):
                if let integer = Int(exactly: value) {
                    try container.encode(integer)
                } else {
                    try container.encode(value)
                }
            case let .string(value):
                try container.encode(value)
            case let .array(values):
                try container.encode(values)
            case let .object(values):
                try container.encode(values)
        }
    }
}
