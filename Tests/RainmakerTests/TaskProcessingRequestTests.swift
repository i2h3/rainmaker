// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// The requests the task processing calls send and how they map the answers, against a mocked session with bodies as Nextcloud 35.0.4 answers.
///
@Suite("Task Processing Requests") struct TaskProcessingRequestTests: TransferTesting {
    ///
    /// A text to speech task right after scheduling, with the defaults the server filled in.
    ///
    let scheduled = #"{"ocs":{"meta":{"status":"ok","statuscode":200,"message":"OK"},"data":{"task":{"id":15,"type":"core:text2speech","lastUpdated":1797501303,"status":"STATUS_SCHEDULED","userId":"admin","appId":"rainmaker","input":{"voice":"voice_1787","speed":1,"input":"Hello from Rainmaker."},"output":null,"customId":"","completionExpectedAt":1797501363,"progress":null,"scheduledAt":1797501303,"startedAt":null,"endedAt":null,"allowCleanup":true,"includeWatermark":false,"userFacingErrorMessage":null,"preferStreaming":false}}}}"#

    ///
    /// The same task once it succeeded.
    ///
    let successful = #"{"ocs":{"meta":{"status":"ok","statuscode":200,"message":"OK"},"data":{"task":{"id":15,"type":"core:text2speech","lastUpdated":1797501306,"status":"STATUS_SUCCESSFUL","userId":"admin","appId":"rainmaker","input":{"voice":"voice_1787","speed":1,"input":"Hello from Rainmaker."},"output":{"speech":113},"customId":"","completionExpectedAt":1797501363,"progress":1,"scheduledAt":1797501303,"startedAt":1797501303,"endedAt":1797501306,"allowCleanup":true,"includeWatermark":false,"userFacingErrorMessage":null,"preferStreaming":false}}}}"#

    ///
    /// The JSON body of `request` as a dictionary.
    ///
    private func jsonBody(of request: URLRequest) throws -> [String: Any] {
        let body = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    @Test("Schedules a task with its input")
    func schedule() async throws {
        let mock = MockRequesting(string: scheduled)
        let task = try await makeServer(session: mock).scheduleTask(ofType: TaskType.textToSpeech, input: ["input": .string("Hello from Rainmaker.")], appId: "rainmaker", includeWatermark: false)
        let request = try #require(mock.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/ocs/v2.php/taskprocessing/schedule")
        #expect(try jsonBody(of: request) as NSDictionary == ["type": "core:text2speech", "input": ["input": "Hello from Rainmaker."], "appId": "rainmaker", "includeWatermark": false] as NSDictionary)

        #expect(task.id == 15)
        #expect(task.status == .scheduled)
        #expect(task.customId == nil)
        #expect(task.output == nil)
        #expect(task.input["voice"] == .string("voice_1787"))
        #expect(task.input["speed"]?.intValue == 1)
        #expect(task.scheduling == Date(timeIntervalSince1970: 1_797_501_303))
    }

    @Test("File identifiers are sent as integers")
    func integerInput() throws {
        let body = ScheduleTaskRequest(type: TaskType.audioToText, input: ["input": .number(116)], appId: "rainmaker", customId: "x", includeWatermark: true)
        let json = try String(decoding: JSONEncoder().encode(body), as: UTF8.self)
        #expect(json.contains(#""input":{"input":116}"#))
    }

    @Test("Reports a successful task with its output")
    func retrieve() async throws {
        let mock = MockRequesting(string: successful)
        let task = try await makeServer(session: mock).task(15)
        #expect(mock.requests.first?.url?.path == "/ocs/v2.php/taskprocessing/task/15")
        #expect(task.status == .successful)
        #expect(task.status.hasEnded)
        #expect(task.output?["speech"]?.intValue == 113)
        #expect(task.progress == 1)
    }

    @Test("A missing provider is reported as precondition failure")
    func noProvider() async {
        let mock = MockRequesting(string: #"{"ocs":{"meta":{"status":"failure","statuscode":412,"message":""},"data":{"message":"No suitable provider available"}}}"#, statusCode: 412)
        await #expect(throws: RainmakerError.unexpectedStatus(code: 412)) {
            try await makeServer(session: mock).scheduleTask(ofType: TaskType.textToSpeech, input: ["input": .string("Hello")], appId: "rainmaker")
        }
    }

    @Test("A missing task is not found")
    func missing() async {
        await #expect(throws: RainmakerError.notFound) {
            try await makeServer(session: MockRequesting(string: "", statusCode: 404)).task(99)
        }
    }

    @Test("Cancels and deletes tasks")
    func cancelAndDelete() async throws {
        let mock = MockRequesting(string: #"{"ocs":{"meta":{"status":"ok","statuscode":200,"message":"OK"},"data":[]}}"#)
        let server = makeServer(session: mock)
        try await server.cancelTask(15)
        try await server.deleteTask(15)
        #expect(mock.requests.map(\.httpMethod) == ["POST", "DELETE"])
        #expect(mock.requests.map { $0.url?.path } == ["/ocs/v2.php/taskprocessing/tasks/15/cancel", "/ocs/v2.php/taskprocessing/task/15"])
    }

    @Test("Downloads a task file")
    func download() async throws {
        let mock = MockRequesting(body: Data("ID3".utf8), headerFields: ["Content-Type": "audio/mpeg"])
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("TaskProcessingRequestTests-\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: destination) }

        let contentType = try await makeServer(session: mock).downloadTaskFile(113, ofTask: 15, to: destination)
        #expect(mock.requests.first?.url?.path == "/ocs/v2.php/taskprocessing/tasks/15/file/113")
        #expect(contentType == "audio/mpeg")
        #expect(try Data(contentsOf: destination) == Data("ID3".utf8))
    }

    @Test("A download without force never replaces a file, also not one which appears meanwhile", arguments: [false, true])
    func downloadOntoFile(appearsMeanwhile: Bool) async throws {
        let folder = try makeFolder(appearsMeanwhile ? [:] : ["speech.mp3": "mine"])
        let destination = folder.appendingPathComponent("speech.mp3")

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let mock = MockRequesting { _ in
            try Data("mine".utf8).write(to: destination)
            return (Data("ID3".utf8), 200, nil)
        }

        await #expect(throws: RainmakerError.fileAlreadyExists(destination)) {
            try await makeServer(session: mock).downloadTaskFile(113, ofTask: 15, to: destination)
        }

        // A file which is there from the start spares the request.
        #expect(mock.requests.count == (appearsMeanwhile ? 1 : 0))
        #expect(try text(of: destination) == "mine")
        #expect(try contents(of: folder) == ["speech.mp3"])
    }

    @Test("Mixed values decode")
    func mixedValues() throws {
        let values = try JSONDecoder().decode([String: TaskValue].self, from: Data(#"{"text":"a","number":1.5,"file":7,"list":["x",2]}"#.utf8))
        #expect(values == ["text": .string("a"), "number": .number(1.5), "file": .number(7), "list": .array([.string("x"), .number(2)])])
        #expect(values["number"]?.intValue == nil)
        #expect(values["file"]?.intValue == 7)
        #expect(values["text"]?.stringValue == "a")
    }

    @Test("An unknown status is unknown")
    func unknownStatus() throws {
        let status = try JSONDecoder().decode(ProcessingTaskStatus.self, from: Data(#""STATUS_PAUSED""#.utf8))
        #expect(status == .unknown)
        #expect(status.hasEnded == false)
    }
}
