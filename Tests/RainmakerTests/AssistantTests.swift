// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import RainmakerTestServerTags
import Testing

///
/// About chatting with Nextcloud Assistant against the app itself.
///
/// The fixtures are recorded against a container with Assistant and the AI providers of the server's app `testing`, whose answers are canned, so no AI service is involved. Every test deletes the session it creates.
///
/// The fixture tree tells requests apart by method and path but not by query, so a test sends each request only once, except for the polling in ``answer(_:)``, whose last response is the one which is kept.
/// Voice messages, actions to confirm and every failure are covered by the suites with mocked sessions instead, such as ``AssistantMessageRequestTests``.
///
/// Calls go through ``Serving``, whose requirements have no default arguments, so every argument is spelled out.
///
@Suite("Assistant") struct AssistantTests: ServerTesting {
    ///
    /// The server versions this suite has fixtures for.
    ///
    static let versions = ServerVersion.allCases.filter(\.recordsAssistant)

    @Test("The app is advertised and there is something to answer with", arguments: versions)
    func availability(_ serverVersion: ServerVersion) async throws {
        let server = try makeServer(serverVersion: serverVersion)
        let assistant = try #require(try await server.capabilities().get(Assistant.self))
        #expect(assistant.isEnabled)

        let types = try await server.taskTypes()
        let chat = try #require(types.first { $0.id == TaskType.textToTextChat })
        #expect(chat.inputShape.keys.sorted() == ["history", "input", "system_prompt"])
        #expect(chat.outputShape.keys.sorted() == ["output"])
    }

    @Test("A session from its creation to its deletion", arguments: versions)
    func session(_ serverVersion: ServerVersion) async throws {
        let server = try makeServer(serverVersion: serverVersion)
        let created = try await server.createAssistantSession(title: "Rainmaker")
        #expect(created.title == "Rainmaker")

        try await server.updateAssistantSession(created.id, title: "Rainmaker Renamed", isRemembered: nil)
        let sessions = try await server.assistantSessions()
        #expect(sessions.first { $0.id == created.id }?.title == "Rainmaker Renamed")

        try await server.deleteAssistantSession(created.id)
    }

    @Test("A question and its answer", arguments: versions)
    func answer(_ serverVersion: ServerVersion) async throws {
        let server = try makeServer(serverVersion: serverVersion)
        let session = try await server.createAssistantSession(title: nil)
        let question = try await server.sendAssistantMessage("What is Nextcloud?", attachments: [], toSession: session.id)
        #expect(question.role == .human)
        #expect(question.content == "What is Nextcloud?")

        let task = try await server.requestAssistantReply(inSession: session.id)
        #expect(try await server.assistantSessionState(session.id) == AssistantSessionState(replyTaskId: task))

        var reply = try await server.assistantReply(forTask: task, inSession: session.id)

        // Only a recording waits here, because the last response replaces the ones before.
        for _ in 0 ..< 60 {
            guard case .pending = reply else {
                break
            }

            try await Task.sleep(nanoseconds: 1_000_000_000)
            reply = try await server.assistantReply(forTask: task, inSession: session.id)
        }

        guard case let .completed(answer) = reply else {
            Issue.record("Expected an answer, got \(reply)")
            return
        }

        #expect(answer.role == .assistant)
        #expect(answer.content.contains("What is Nextcloud?"))

        let messages = try await server.assistantMessages(inSession: session.id, limit: 20, skippingNewest: 0)
        #expect(messages.suffix(2).map(\.id) == [question.id, answer.id])
        #expect(try await server.assistantMessage(answer.id, inSession: session.id).content == answer.content)

        let matches = try await server.searchAssistantMessages("What is Nextcloud")
        #expect(matches.contains { $0.sessionId == session.id })

        try await server.deleteAssistantMessage(answer.id, inSession: session.id)
        try await server.deleteAssistantSession(session.id)
    }

    @Test("A file attached to a question", arguments: versions)
    func attachment(_ serverVersion: ServerVersion) async throws {
        let server = try makeServer(serverVersion: serverVersion)
        let session = try await server.createAssistantSession(title: nil)
        let upload = try await server.uploadAssistantFile(Data("# Rainmaker\n".utf8), fileName: "Rainmaker Test.md")
        let attachment = AssistantAttachment(type: .file, fileId: upload.fileId)
        let question = try await server.sendAssistantMessage("What does this file say?", attachments: [attachment], toSession: session.id)
        #expect(question.attachments.map(\.fileId) == [upload.fileId])

        let destination = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

        defer {
            try? FileManager.default.removeItem(at: destination)
        }

        _ = try await server.downloadAssistantAttachment(attachment, of: question, to: destination, force: false)
        #expect(try String(contentsOf: destination, encoding: .utf8) == "# Rainmaker\n")

        try await server.deleteAssistantSession(session.id)
    }

    @Test("A session which does not exist", arguments: versions)
    func missingSession(_ serverVersion: ServerVersion) async throws {
        let server = try makeServer(serverVersion: serverVersion)

        await #expect(throws: RainmakerError.notFound) {
            _ = try await server.assistantMessages(inSession: 999_999, limit: 20, skippingNewest: 0)
        }

        await #expect(throws: RainmakerError.notFound) {
            _ = try await server.assistantSessionState(999_999)
        }
    }
}
