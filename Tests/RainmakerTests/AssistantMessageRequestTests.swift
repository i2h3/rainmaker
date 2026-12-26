// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// The requests the Assistant message and answer calls send and how they map the answers, against a mocked session with bodies as Assistant 4.3.0 answers.
///
@Suite("Assistant Message Requests") struct AssistantMessageRequestTests {
    ///
    /// The address every mocked server uses.
    ///
    let serverAddress = URL(string: "http://localhost/")!

    ///
    /// A voice message of the user before it was answered, as the server lists it.
    ///
    let voiceMessage = #"{"id":14,"session_id":5,"role":"human","content":"","timestamp":1797501332,"ocp_task_id":0,"sources":"[]","reasoning":null,"attachments":[{"type":"Audio","file_id":115}]}"#

    ///
    /// A text answer as `check_generation` returns it once complete.
    ///
    let completedAnswer = #"{"id":10,"session_id":3,"role":"assistant","content":"Nextcloud is a self-hosted collaboration platform.","timestamp":1797498206,"ocp_task_id":7,"sources":"[]","reasoning":"","attachments":[],"sessionAgencyPendingActions":null}"#

    ///
    /// A spoken answer whose audio is the output of the message's own task.
    ///
    let spokenAnswer = #"{"id":17,"session_id":6,"role":"assistant","content":"It keeps files, calendars and contacts on a server you control.","timestamp":1797501500,"ocp_task_id":21,"sources":"[\"Wikipedia\"]","reasoning":"","attachments":[{"type":"Audio","file_id":120,"remote_audio_id":"audio_abc"}],"sessionAgencyPendingActions":null}"#

    ///
    /// Create a server answering every request through `session`.
    ///
    private func makeServer(session: any Requesting) -> Server {
        Server(address: serverAddress, password: "admin", user: "admin", session: session, userAgent: "RainmakerTests")
    }

    ///
    /// A mock which answers that the task of an answer succeeded, as many seconds ago as given, but that no message carries it.
    ///
    private func makeSession(secondsSinceSuccess seconds: TimeInterval) -> MockRequesting {
        let end = Int(Date(timeIntervalSinceNow: -seconds).timeIntervalSince1970)

        return MockRequesting { request in
            if request.url?.path == "/ocs/v2.php/taskprocessing/task/17" {
                return (Data(#"{"ocs":{"meta":{"status":"ok","statuscode":200,"message":"OK"},"data":{"task":{"id":17,"type":"core:text2text:chat","status":"STATUS_SUCCESSFUL","appId":"assistant:chatty-llm","input":{},"output":{},"endedAt":\#(end)}}}}"#.utf8), 200, nil)
            }

            return (Data(#"{"task_status":3}"#.utf8), 417, nil)
        }
    }

    ///
    /// The JSON body of `request` as a dictionary.
    ///
    private func jsonBody(of request: URLRequest) throws -> [String: Any] {
        let body = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    ///
    /// The query items of `request`.
    ///
    private func query(of request: URLRequest) throws -> [String: String] {
        let url = try #require(request.url)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    @Test("Loads a page of messages")
    func list() async throws {
        let mock = MockRequesting(string: "[\(voiceMessage)]")
        let messages = try await makeServer(session: mock).assistantMessages(inSession: 5, limit: 30, skippingNewest: 20)
        let request = try #require(mock.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/ocs/v2.php/apps/assistant/chat/messages")
        #expect(try query(of: request) == ["sessionId": "5", "limit": "30", "cursor": "20"])

        let message = try #require(messages.first)
        #expect(message.role == .human)
        #expect(message.content == "")
        #expect(message.taskId == nil)
        #expect(message.attachments == [AssistantAttachment(type: .audio, fileId: 115)])
        #expect(message.reasoning == nil)
        #expect(message.creation == Date(timeIntervalSince1970: 1_797_501_332))
    }

    @Test("Loads one message")
    func single() async throws {
        let mock = MockRequesting(string: voiceMessage)
        let message = try await makeServer(session: mock).assistantMessage(14, inSession: 5)
        #expect(mock.requests.first?.url?.path == "/ocs/v2.php/apps/assistant/chat/sessions/5/messages/14")
        #expect(message.id == 14)
    }

    @Test("Sends a voice message as the user without renaming the session")
    func send() async throws {
        let mock = MockRequesting(string: #"{"id":14,"session_id":5,"role":"human","content":"","timestamp":1797501332,"ocp_task_id":null,"sources":"[]","reasoning":null,"attachments":[{"type":"Audio","file_id":115}]}"#)
        let message = try await makeServer(session: mock).sendAssistantMessage("", attachments: [AssistantAttachment(type: .audio, fileId: 115)], toSession: 5)
        let request = try #require(mock.requests.first)
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path == "/ocs/v2.php/apps/assistant/chat/new_message")
        #expect(try jsonBody(of: request) as NSDictionary == ["sessionId": 5, "role": "human", "content": "", "attachments": [["type": "Audio", "file_id": 115]]] as NSDictionary)
        #expect(message.taskId == nil)
    }

    @Test("Deletes a message")
    func delete() async throws {
        let mock = MockRequesting(string: "[]")
        try await makeServer(session: mock).deleteAssistantMessage(14, inSession: 5)
        let request = try #require(mock.requests.first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.path == "/ocs/v2.php/apps/assistant/chat/delete_message")
        #expect(try query(of: request) == ["messageId": "14", "sessionId": "5"])
    }

    @Test("Requests an answer and returns its task")
    func requestReply() async throws {
        let mock = MockRequesting(string: #"{"taskId":17}"#)
        let taskId = try await makeServer(session: mock).requestAssistantReply(inSession: 5)
        let request = try #require(mock.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/ocs/v2.php/apps/assistant/chat/generate")
        #expect(try query(of: request) == ["sessionId": "5"])
        #expect(taskId == 17)
    }

    @Test("A running answer is pending")
    func pending() async throws {
        let mock = MockRequesting(string: #"{"task_status":2,"slow_pickup":false}"#, statusCode: 417)
        let reply = try await makeServer(session: mock).assistantReply(forTask: 17, inSession: 5)
        #expect(reply == .pending(slowPickup: false))
        #expect(try query(of: #require(mock.requests.first)) == ["taskId": "17", "sessionId": "5"])
    }

    @Test("An answer whose message was not stored yet is pending")
    func unstoredAnswer() async throws {
        let reply = try await makeServer(session: makeSession(secondsSinceSuccess: 120)).assistantReply(forTask: 17, inSession: 5)
        #expect(reply == .pending(slowPickup: false))
    }

    @Test("An answer whose message does not exist any more is not found")
    func lostAnswer() async {
        await #expect(throws: RainmakerError.notFound) {
            try await makeServer(session: makeSession(secondsSinceSuccess: 3600)).assistantReply(forTask: 17, inSession: 5)
        }
    }

    @Test("A complete text answer")
    func completed() async throws {
        let reply = try await makeServer(session: MockRequesting(string: completedAnswer)).assistantReply(forTask: 7, inSession: 3)
        guard case let .completed(message) = reply else {
            Issue.record("Expected a completed answer, got \(reply)")
            return
        }

        #expect(message.role == .assistant)
        #expect(message.taskId == 7)
        #expect(message.reasoning == nil)
        #expect(message.sources.isEmpty)
    }

    @Test("A complete spoken answer carries its audio and sources")
    func spoken() async throws {
        let reply = try await makeServer(session: MockRequesting(string: spokenAnswer)).assistantReply(forTask: 21, inSession: 6)
        guard case let .completed(message) = reply else {
            Issue.record("Expected a completed answer, got \(reply)")
            return
        }

        #expect(message.attachments == [AssistantAttachment(type: .audio, fileId: 120)])
        #expect(message.sources == ["Wikipedia"])
    }

    @Test("A failed answer carries the message for the user")
    func failed() async throws {
        let mock = MockRequesting(string: #"{"error":"task_failed_or_canceled","task_status":4,"userFacingErrorMessage":null}"#, statusCode: 400)
        let reply = try await makeServer(session: mock).assistantReply(forTask: 17, inSession: 5)
        #expect(reply == .failed(userFacingMessage: nil))
    }

    @Test("Unknown roles and attachment types survive")
    func unknownValues() throws {
        let json = #"{"id":1,"session_id":1,"role":"system","content":"x","timestamp":0,"ocp_task_id":3,"sources":"not json","reasoning":"thought","attachments":[{"type":"Video","file_id":9,"ocp_task_id":4}]}"#
        let message = try JSONDecoder().decode(AssistantMessage.self, from: Data(json.utf8))
        #expect(message.role == .other("system"))
        #expect(message.attachments == [AssistantAttachment(type: .other("Video"), fileId: 9, taskId: 4)])
        #expect(message.sources.isEmpty)
        #expect(message.reasoning == "thought")
    }
}
