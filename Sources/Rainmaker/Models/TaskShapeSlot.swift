// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// One input or output slot of a ``TaskType``, such as the text a speech is generated from or the audio a transcript is made of.
///
/// The ``ProcessingTask/input`` and ``ProcessingTask/output`` of a task are keyed by the names under which a ``TaskType`` lists its slots.
///
public struct TaskShapeSlot: Model, Decodable, Hashable {
    ///
    /// The label of the slot, translated into the account's language.
    ///
    public let name: String

    ///
    /// What the slot is for, translated into the account's language.
    ///
    public let description: String

    ///
    /// The kind of value the slot takes, such as `Text`, `Number`, `Audio`, `Image`, `Video`, `File`, `Enum` or a list variant like `ListOfTexts`, kept as the server names it.
    ///
    public let type: String

    ///
    /// Create a slot, for example to stand in for a server in tests.
    ///
    public init(name: String, description: String, type: String) {
        self.name = name
        self.description = description
        self.type = type
    }
}
