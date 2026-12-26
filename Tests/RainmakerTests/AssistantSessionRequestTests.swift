// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// The requests the Assistant session calls send and how they map the answers, against a mocked session with bodies as Assistant 4.3.0 answers.
///
@Suite("Assistant Session Requests") struct AssistantSessionRequestTests {
    ///
    /// The address every mocked server uses.
    ///
    let serverAddress = URL(string: "http://localhost/")!

    ///
    /// A session object as the server sends it.
    ///
    let session = #"{"id":2,"user_id":"admin","title":"Chat","timestamp":1797497285,"agency_conversation_token":null,"agency_pending_actions":null,"summary":null,"is_summary_up_to_date":false,"is_remembered":false,"assignment_id":null}"#

    ///
    /// The answer of a missing route, which comes from OCS itself rather than from the Assistant app.
    ///
    let missingRoute = #"{"ocs":{"meta":{"status":"failure","statuscode":998,"message":"Invalid query, please check the syntax."},"data":[]}}"#

    ///
    /// Create a server answering every request through `session`.
    ///
    private func makeServer(session: any Requesting, user: String? = "admin", password: String? = "admin") -> Server {
        Server(address: serverAddress, password: password, user: user, session: session, userAgent: "RainmakerTests")
    }

    ///
    /// The JSON body of `request` as a dictionary.
    ///
    private func jsonBody(of request: URLRequest) throws -> [String: Any] {
        let body = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    @Test("Lists sessions without assignments")
    func list() async throws {
        let mock = MockRequesting(string: "[\(session)]")
        let sessions = try await makeServer(session: mock).assistantSessions()
        let request = try #require(mock.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/ocs/v2.php/apps/assistant/chat/sessions")
        #expect(request.url?.query == "isAssignment=false")
        #expect(request.value(forHTTPHeaderField: "OCS-APIRequest") == "true")
        #expect(sessions == [AssistantSession(id: 2, title: "Chat", creation: Date(timeIntervalSince1970: 1_797_497_285), isRemembered: false)])
    }

    @Test("Creates a session with a title")
    func create() async throws {
        let mock = MockRequesting(string: #"{"session":\#(session)}"#)
        let created = try await makeServer(session: mock).createAssistantSession(title: "Chat")
        let request = try #require(mock.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/ocs/v2.php/apps/assistant/chat/sessions")
        #expect(try jsonBody(of: request) as NSDictionary == ["title": "Chat"] as NSDictionary)
        #expect(created.id == 2)
    }

    @Test("Updates only what is given")
    func update() async throws {
        let mock = MockRequesting(string: "[]")
        try await makeServer(session: mock).updateAssistantSession(2, isRemembered: true)
        let request = try #require(mock.requests.first)
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path == "/ocs/v2.php/apps/assistant/chat/sessions/2")
        #expect(try jsonBody(of: request) as NSDictionary == ["is_remembered": true] as NSDictionary)
    }

    @Test("Deletes a session")
    func delete() async throws {
        let mock = MockRequesting(string: "[]")
        try await makeServer(session: mock).deleteAssistantSession(2)
        let request = try #require(mock.requests.first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.path == "/ocs/v2.php/apps/assistant/chat/sessions/2")
    }

    @Test("Searches messages outside assignments")
    func search() async throws {
        let mock = MockRequesting(string: #"[{"session_id":2,"count":3,"last_match_id":17}]"#)
        let matches = try await makeServer(session: mock).searchAssistantMessages("release notes")
        let request = try #require(mock.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/ocs/v2.php/apps/assistant/chat/search")
        #expect(request.url?.query == "query=release%20notes&isAssignment=false")
        #expect(matches == [AssistantSearchMatch(sessionId: 2, messageCount: 3, newestMessageId: 17)])
    }

    @Test("A too short search query is refused")
    func shortSearch() async {
        let mock = MockRequesting(string: #"{"error":"The search query must be at least 3 characters long"}"#, statusCode: 400)
        await #expect(throws: RainmakerError.unexpectedStatus(code: 400)) {
            try await makeServer(session: mock).searchAssistantMessages("ci")
        }
    }

    @Test("A missing session is not found")
    func missingSession() async {
        let mock = MockRequesting(string: #"{"error":"Session not found"}"#, statusCode: 404)
        await #expect(throws: RainmakerError.notFound) {
            try await makeServer(session: mock).updateAssistantSession(99999, title: "x")
        }
    }

    @Test("A missing app is reported as unavailable")
    func missingApp() async {
        let mock = MockRequesting(string: missingRoute, statusCode: 404)
        await #expect(throws: RainmakerError.appUnavailable(app: "assistant")) {
            try await makeServer(session: mock).assistantSessions()
        }
    }

    @Test("An app the account may not use is reported as unavailable")
    func restrictedApp() async {
        let mock = MockRequesting(string: #"{"message":"App is not enabled"}"#, statusCode: 412)
        await #expect(throws: RainmakerError.appUnavailable(app: "assistant")) {
            try await makeServer(session: mock).assistantSessions()
        }
    }

    @Test("Requires credentials")
    func credentials() async {
        await #expect(throws: RainmakerError.credentialsRequired) {
            try await makeServer(session: MockRequesting(string: "[]"), user: nil, password: nil).assistantSessions()
        }
    }

    @Test("A session without title and timestamp decodes")
    func sparseSession() throws {
        let decoded = try JSONDecoder().decode(AssistantSession.self, from: Data(#"{"id":5,"title":null,"timestamp":null,"is_remembered":true}"#.utf8))
        #expect(decoded == AssistantSession(id: 5, title: nil, creation: nil, isRemembered: true))
    }
}
