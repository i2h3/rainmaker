// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A JSON value of any kind as text: a string as it is, everything else as its compact JSON, which is how ``AssistantAction/arguments`` keeps arguments of any type showable.
///
struct AssistantActionArgument: Decodable {
    ///
    /// The value as text.
    ///
    let text: String

    ///
    /// Decode a string as it is and any other value as its JSON.
    ///
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()

        if let string = try? container.decode(String.self) {
            text = string
        } else if let value = try? container.decode(JSONValue.self) {
            let encoder = JSONEncoder()
            // The order of the keys would change with every answer, and the same arguments would compare as different ones.
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            text = try String(decoding: encoder.encode(value), as: UTF8.self)
        } else {
            text = ""
        }
    }
}
