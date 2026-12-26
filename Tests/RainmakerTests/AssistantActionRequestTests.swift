// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// Confirming and rejecting the actions Context Agent proposes, against a mocked session with bodies as Assistant 4.3.0 with Context Agent 2.13.0 answers.
///
@Suite("Assistant Action Requests") struct AssistantActionRequestTests {
    ///
    /// The address every mocked server uses.
    ///
    let serverAddress = URL(string: "http://localhost/")!

    ///
    /// The pending action as the server lists it, after it replaced the tool's name with a translated title and added an icon.
    ///
    let action = #"{"name":"Send a message to a Talk conversation","args":{"conversation_name":"Alice","message":"Hello from Rainmaker.","silent":false,"recipients":["alice","bob"],"file":{"path":"/Plan.md","name":"Plan.md","size":12,"shared":true,"owner":"alice"}},"id":"k70U3EG8h","type":"tool_call","impulse_radius":"external","destructive":false,"reversibility":"irreversible","item_count":1,"item_count_exact":true,"unchecked":[],"highlighted":["message"],"labels":{"conversation":"Alice"},"icon":"Send"}"#

    ///
    /// Create a server answering every request through `session`.
    ///
    private func makeServer(session: any Requesting) -> Server {
        Server(address: serverAddress, password: "admin", user: "admin", session: session, userAgent: "RainmakerTests")
    }

    ///
    /// The query items of `request`.
    ///
    private func query(of request: URLRequest) throws -> [String: String] {
        let url = try #require(request.url)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    @Test("An answer waiting for confirmation carries its actions")
    func needsConfirmation() async throws {
        let body = #"{"id":19,"session_id":3,"role":"assistant","content":"","timestamp":1797503000,"ocp_task_id":30,"sources":"[]","reasoning":"","attachments":[],"sessionAgencyPendingActions":[\#(action)]}"#
        let reply = try await makeServer(session: MockRequesting(string: body)).assistantReply(forTask: 30, inSession: 3)

        guard case let .needsConfirmation(message, actions) = reply else {
            Issue.record("Expected a confirmation, got \(reply)")
            return
        }

        #expect(message.content.isEmpty)

        let action = try #require(actions.first)
        #expect(action.id == "k70U3EG8h")
        #expect(action.name == "Send a message to a Talk conversation")
        #expect(action.icon == "Send")
        #expect(action.arguments == ["conversation_name": "Alice", "message": "Hello from Rainmaker.", "silent": "false", "recipients": #"["alice","bob"]"#, "file": #"{"name":"Plan.md","owner":"alice","path":"/Plan.md","shared":true,"size":12}"#])
        #expect(action.highlightedArguments == ["message"])
        #expect(action.labels == ["conversation": ["Alice"]])
        #expect(action.isDestructive == false)
        #expect(action.isIrreversible)
        #expect(action.impulseRadius == "external")
    }

    @Test("An answer without actions is complete")
    func completedWithoutActions() async throws {
        let body = #"{"id":20,"session_id":3,"role":"assistant","content":"Done.","timestamp":1797503000,"ocp_task_id":31,"sources":"[]","reasoning":"","attachments":[],"sessionAgencyPendingActions":null}"#
        let reply = try await makeServer(session: MockRequesting(string: body)).assistantReply(forTask: 31, inSession: 3)

        guard case let .completed(message) = reply else {
            Issue.record("Expected a completed answer, got \(reply)")
            return
        }

        #expect(message.content == "Done.")
    }

    @Test("The state of a session names the waiting actions")
    func pending() async throws {
        let mock = MockRequesting(string: #"{"messageTaskId":null,"titleTaskId":null,"sessionTitle":"Chat","is_remembered":false,"sessionAgencyPendingActions":[\#(action)]}"#)
        let state = try await makeServer(session: mock).assistantSessionState(3)
        let request = try #require(mock.requests.first)
        #expect(request.url?.path == "/ocs/v2.php/apps/assistant/chat/check_session")
        #expect(try query(of: request) == ["sessionId": "3"])
        #expect(state.replyTaskId == nil)
        #expect(state.pendingActions.map(\.id) == ["k70U3EG8h"])
    }

    @Test("The state of a session names the running answer")
    func running() async throws {
        let mock = MockRequesting(string: #"{"messageTaskId":42,"titleTaskId":43,"sessionTitle":"Chat","is_remembered":false,"sessionAgencyPendingActions":null}"#)
        #expect(try await makeServer(session: mock).assistantSessionState(3) == AssistantSessionState(replyTaskId: 42))
    }

    @Test("Actions without an identifier keep theirs each time they are read")
    func stableIdentifiers() async throws {
        let mock = MockRequesting(string: #"{"messageTaskId":null,"titleTaskId":null,"sessionTitle":"Chat","is_remembered":false,"sessionAgencyPendingActions":[{"name":"delete_file","args":{"path":"/a"}},{"name":"delete_file","args":{"path":"/b"}}]}"#)
        let server = makeServer(session: mock)
        let first = try await server.assistantSessionState(3)
        let second = try await server.assistantSessionState(3)
        #expect(first == second)
        #expect(Set(first.pendingActions.map(\.id)).count == 2)
    }

    @Test("Answering adds an empty message and asks for the next answer with the confirmation", arguments: [true, false])
    func answer(confirming: Bool) async throws {
        let mock = MockRequesting { request in
            if request.httpMethod == "PUT" {
                return (Data(#"{"id":21,"session_id":3,"role":"human","content":"","timestamp":1797503100,"ocp_task_id":null,"sources":"[]","reasoning":null,"attachments":[]}"#.utf8), 200, nil)
            }

            return (Data(#"{"taskId":41}"#.utf8), 200, nil)
        }

        let taskId = try await makeServer(session: mock).answerAssistantActions(confirming: confirming, inSession: 3)
        #expect(taskId == 41)
        #expect(mock.requests.map(\.httpMethod) == ["PUT", "GET"])

        let body = try #require(mock.requests[0].httpBody)
        let message = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        #expect(message["content"] as? String == "")
        #expect(message["role"] as? String == "human")

        #expect(mock.requests[1].url?.path == "/ocs/v2.php/apps/assistant/chat/generate")
        #expect(try query(of: mock.requests[1]) == ["sessionId": "3", "agencyConfirm": confirming ? "1" : "0"])
    }

    @Test("A sparse action decodes")
    func sparseAction() throws {
        let action = try JSONDecoder().decode(AssistantAction.self, from: Data(#"{"name":"made_up_tool","args":{}}"#.utf8))
        #expect(action.name == "made_up_tool")
        #expect(action.icon == nil)
        #expect(action.arguments.isEmpty)
        #expect(action.highlightedArguments.isEmpty)
        #expect(action.isIrreversible == false)
    }
}
