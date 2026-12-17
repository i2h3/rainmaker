// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A label of an ``AssistantAction``, which the server sends as one text or as a list of texts.
///
struct AssistantActionLabel: Decodable {
    ///
    /// The texts, one or more.
    ///
    let texts: [String]

    ///
    /// Decode one text or a list of texts.
    ///
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()

        if let text = try? container.decode(String.self) {
            texts = [text]
        } else {
            texts = try container.decode([String].self)
        }
    }
}
