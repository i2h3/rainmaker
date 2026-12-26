// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// The request ``Server/taskTypes()`` sends and how it maps the answer, against a mocked session.
///
@Suite("Task Types Requests") struct TaskTypesRequestTests {
    ///
    /// The address every mocked server uses.
    ///
    let serverAddress = URL(string: "http://localhost/")!

    ///
    /// An answer as Nextcloud 35.0.4 with Assistant 4.3.0 and a text to speech provider gives it, shortened to two task types and with English labels.
    ///
    let types = #"{"ocs":{"meta":{"status":"ok","statuscode":200,"message":"OK"},"data":{"types":{"core:text2speech":{"name":"Generate speech","description":"Generate speech from a transcript","optionalInputShape":{"voice":{"name":"Voice","description":"The voice to use","type":"Enum"},"speed":{"name":"Speed","description":"Speed of the generated audio","type":"Number"}},"inputShapeEnumValues":[],"inputShapeDefaults":[],"inputShape":{"input":{"name":"Prompt","description":"Write transcript that you want the assistant to generate speech from","type":"Text"}},"optionalInputShapeEnumValues":{"voice":[{"name":"voice_1787","value":"voice_1787"}]},"optionalInputShapeDefaults":{"voice":"voice_1787","speed":1},"outputShape":{"speech":{"name":"Output speech","description":"The generated speech","type":"Audio"}},"outputShapeEnumValues":[],"optionalOutputShape":[],"optionalOutputShapeEnumValues":[],"isInternal":false},"core:audio2audio:chat":{"name":"Audio chat","description":"Voice chat with the assistant","optionalInputShape":[],"inputShapeEnumValues":[],"inputShapeDefaults":[],"inputShape":{"system_prompt":{"name":"System prompt","description":"Define rules and assumptions that the assistant should follow during the conversation.","type":"Text"},"input":{"name":"Chat voice message","description":"Describe a task that you want the assistant to do or ask a question","type":"Audio"},"history":{"name":"Chat history","description":"The history of chat messages before the current message, starting with a message by the user","type":"ListOfTexts"}},"optionalInputShapeEnumValues":[],"optionalInputShapeDefaults":[],"outputShape":{"input_transcript":{"name":"Input transcript","description":"Transcription of the audio input","type":"Text"},"output":{"name":"Response voice message","description":"The generated voice response as part of the conversation","type":"Audio"},"output_transcript":{"name":"Output transcript","description":"Transcription of the audio output","type":"Text"}},"outputShapeEnumValues":[],"optionalOutputShape":[],"optionalOutputShapeEnumValues":[],"isInternal":false}}}}}"#

    ///
    /// Create a server answering every request through `session`.
    ///
    private func makeServer(session: any Requesting, user: String? = "admin", password: String? = "admin") -> Server {
        Server(address: serverAddress, password: password, user: user, session: session, userAgent: "RainmakerTests")
    }

    @Test("Requests the OCS task types endpoint")
    func request() async throws {
        let session = MockRequesting(string: types)
        _ = try await makeServer(session: session).taskTypes()
        let request = try #require(session.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/ocs/v2.php/taskprocessing/tasktypes")
        #expect(request.value(forHTTPHeaderField: "OCS-APIRequest") == "true")
    }

    @Test("Maps the types keyed by identifier, ordered by identifier")
    func mapping() async throws {
        let taskTypes = try await makeServer(session: MockRequesting(string: types)).taskTypes()
        #expect(taskTypes.map(\.id) == [TaskType.audioToAudioChat, TaskType.textToSpeech])

        let speech = try #require(taskTypes.last)
        #expect(speech.name == "Generate speech")
        #expect(speech.inputShape["input"]?.type == "Text")
        #expect(speech.optionalInputShape["voice"]?.type == "Enum")
        #expect(speech.outputShape["speech"]?.type == "Audio")
        #expect(speech.isInternal == false)
    }

    @Test("Empty shapes sent as lists decode as empty")
    func emptyShapes() async throws {
        let chat = try #require(try await makeServer(session: MockRequesting(string: types)).taskTypes().first)
        #expect(chat.optionalInputShape.isEmpty)
        #expect(chat.optionalOutputShape.isEmpty)
        #expect(chat.inputShape.count == 3)
    }

    @Test("No task types at all are an empty list")
    func noTypes() async throws {
        let session = MockRequesting(string: #"{"ocs":{"meta":{"status":"ok","statuscode":200,"message":"OK"},"data":{"types":[]}}}"#)
        #expect(try await makeServer(session: session).taskTypes().isEmpty)
    }

    @Test("Requires credentials")
    func credentials() async {
        await #expect(throws: RainmakerError.credentialsRequired) {
            try await makeServer(session: MockRequesting(string: types), user: nil, password: nil).taskTypes()
        }
    }

    @Test("Reports a failure status")
    func failure() async {
        await #expect(throws: RainmakerError.unexpectedStatus(code: 401)) {
            try await makeServer(session: MockRequesting(string: "", statusCode: 401)).taskTypes()
        }
    }
}
