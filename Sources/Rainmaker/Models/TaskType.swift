// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A kind of AI task the server can run, as ``Server/taskTypes()`` lists it, such as transcribing audio or answering in a chat.
///
/// A task type is listed as soon as any provider is registered for it, and that provider can itself depend on other task types for which no provider exists. Nextcloud Assistant, for example, registers providers for ``audioToAudioChat`` that run ``audioToText``, ``textToTextChat`` and ``textToSpeech`` one after another, so a server without any AI backend still lists it. Check the task types a feature is built from rather than only the one it is scheduled as.
///
public struct TaskType: Model, Hashable, Identifiable {
    ///
    /// The identifier of the task type, such as ``textToTextChat``, which ``Server/scheduleTask(ofType:input:appId:customId:includeWatermark:)`` takes.
    ///
    public let id: String

    ///
    /// The name of the task type, translated into the account's language.
    ///
    public let name: String

    ///
    /// What the task type does, translated into the account's language.
    ///
    public let description: String

    ///
    /// The input slots every task of this type requires, keyed by the name ``ProcessingTask/input`` uses.
    ///
    public let inputShape: [String: TaskShapeSlot]

    ///
    /// The input slots a task of this type may carry in addition, keyed by the name ``ProcessingTask/input`` uses.
    ///
    public let optionalInputShape: [String: TaskShapeSlot]

    ///
    /// The output slots every successful task of this type produces, keyed by the name ``ProcessingTask/output`` uses.
    ///
    public let outputShape: [String: TaskShapeSlot]

    ///
    /// The output slots a successful task of this type may produce in addition, keyed by the name ``ProcessingTask/output`` uses.
    ///
    public let optionalOutputShape: [String: TaskShapeSlot]

    ///
    /// Whether the server considers the task type internal, meaning that it is not meant to be offered to users directly.
    ///
    public let isInternal: Bool

    ///
    /// Create a task type, for example to stand in for a server in tests.
    ///
    public init(id: String, name: String, description: String, inputShape: [String: TaskShapeSlot] = [:], optionalInputShape: [String: TaskShapeSlot] = [:], outputShape: [String: TaskShapeSlot] = [:], optionalOutputShape: [String: TaskShapeSlot] = [:], isInternal: Bool = false) {
        self.id = id
        self.name = name
        self.description = description
        self.inputShape = inputShape
        self.optionalInputShape = optionalInputShape
        self.outputShape = outputShape
        self.optionalOutputShape = optionalOutputShape
        self.isInternal = isInternal
    }
}

public extension TaskType {
    ///
    /// The identifier of answering the last message of a chat history with text.
    ///
    static let textToTextChat = "core:text2text:chat"

    ///
    /// The identifier of transcribing audio to text.
    ///
    static let audioToText = "core:audio2text"

    ///
    /// The identifier of generating speech from text.
    ///
    static let textToSpeech = "core:text2speech"

    ///
    /// The identifier of answering spoken input with speech, which is what Nextcloud Assistant schedules for a voice message unless Context Agent is installed.
    ///
    static let audioToAudioChat = "core:audio2audio:chat"
}
