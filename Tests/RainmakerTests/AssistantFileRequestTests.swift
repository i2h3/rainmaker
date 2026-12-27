// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// The requests the Assistant file calls send and how they map the answers, against a mocked session with bodies as Assistant 4.3.0 answers.
///
@Suite("Assistant File Requests") struct AssistantFileRequestTests: TransferTesting {
    ///
    /// The answer to an upload.
    ///
    let uploaded = #"{"ocs":{"meta":{"status":"ok","statuscode":200,"message":"OK"},"data":{"fileId":115,"filePath":"\/admin\/files\/Assistant\/2026-12-17_09.55.32 voice.m4a"}}}"#

    ///
    /// A message written by `role` with the given task, carrying `attachment`.
    ///
    private func message(role: AssistantRole, taskId: Int?, attachment: AssistantAttachment) -> AssistantMessage {
        AssistantMessage(id: 1, sessionId: 2, role: role, content: "", creation: Date(timeIntervalSince1970: 0), taskId: taskId, attachments: [attachment])
    }

    ///
    /// A fresh local destination in the temporary directory.
    ///
    private func makeDestination() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("AssistantFileRequestTests-\(UUID().uuidString).mp3")
    }

    @Test("Uploads bytes as the form field data with the name as query")
    func uploadData() async throws {
        let mock = MockRequesting(string: uploaded)
        let upload = try await makeServer(session: mock).uploadAssistantFile(Data("RIFF".utf8), fileName: "voice.m4a")
        let request = try #require(mock.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/ocs/v2.php/apps/assistant/api/v1/input-file")
        #expect(request.url?.query == "filename=voice.m4a")
        #expect(request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)

        let bodyData = try #require(request.httpBody)
        let body = String(decoding: bodyData, as: UTF8.self)
        #expect(body.contains(#"name="data"; filename="voice.m4a""#))
        #expect(body.contains("RIFF"))
        #expect(upload == AssistantUpload(fileId: 115, path: "/admin/files/Assistant/2026-12-17_09.55.32 voice.m4a"))
    }

    @Test("A refused upload reports its status")
    func refusedUpload() async {
        let mock = MockRequesting(string: #"{"ocs":{"meta":{"status":"failure","statuscode":400,"message":""},"data":"Invalid input data received"}}"#, statusCode: 400)
        await #expect(throws: RainmakerError.unexpectedStatus(code: 400)) {
            try await makeServer(session: mock).uploadAssistantFile(Data(), fileName: "voice.m4a")
        }
    }

    @Test("An upload reports an app which is missing or which the account may not use as unavailable", arguments: [404, 412])
    func unavailableApp(statusCode: Int) async {
        let mock = MockRequesting(body: Data(), statusCode: statusCode)
        await #expect(throws: RainmakerError.appUnavailable(app: "assistant")) {
            try await makeServer(session: mock).uploadAssistantFile(Data(), fileName: "voice.m4a")
        }
    }

    @Test("A download reports an app which the account may not use as unavailable", arguments: [AssistantRole.human, .assistant])
    func restrictedDownload(role: AssistantRole) async {
        let mock = MockRequesting(body: Data(), statusCode: 412)
        let attachment = AssistantAttachment(type: .audio, fileId: 115)
        await #expect(throws: RainmakerError.appUnavailable(app: "assistant")) {
            try await makeServer(session: mock).downloadAssistantAttachment(attachment, of: message(role: role, taskId: 21, attachment: attachment), to: makeDestination())
        }
    }

    @Test("Downloads an attachment of the user from the user's files")
    func downloadHuman() async throws {
        let mock = MockRequesting(body: Data("audio".utf8), headerFields: ["Content-Type": "audio/mp4"])
        let destination = makeDestination()
        defer { try? FileManager.default.removeItem(at: destination) }

        let attachment = AssistantAttachment(type: .audio, fileId: 115)
        let file = try await makeServer(session: mock).downloadAssistantAttachment(attachment, of: message(role: .human, taskId: nil, attachment: attachment), to: destination)
        #expect(mock.requests.first?.url?.path == "/ocs/v2.php/apps/assistant/api/v1/file/115/display")
        #expect(file == AssistantFile(location: destination, contentType: "audio/mp4"))
        #expect(try Data(contentsOf: destination) == Data("audio".utf8))
    }

    @Test("Downloads an answer's attachment through the message's task")
    func downloadAssistantOwnTask() async throws {
        let mock = MockRequesting(body: Data("mp3".utf8), headerFields: ["Content-Type": "audio/mpeg"])
        let destination = makeDestination()
        defer { try? FileManager.default.removeItem(at: destination) }

        let attachment = AssistantAttachment(type: .audio, fileId: 120)
        _ = try await makeServer(session: mock).downloadAssistantAttachment(attachment, of: message(role: .assistant, taskId: 21, attachment: attachment), to: destination)
        #expect(mock.requests.first?.url?.path == "/ocs/v2.php/apps/assistant/api/v1/task/21/output-file/120/download")
    }

    @Test("Downloads an answer's attachment through its own task")
    func downloadAssistantAttachmentTask() async throws {
        let mock = MockRequesting(body: Data("mp3".utf8))
        let destination = makeDestination()
        defer { try? FileManager.default.removeItem(at: destination) }

        let attachment = AssistantAttachment(type: .audio, fileId: 120, taskId: 30)
        let file = try await makeServer(session: mock).downloadAssistantAttachment(attachment, of: message(role: .assistant, taskId: 21, attachment: attachment), to: destination)
        #expect(mock.requests.first?.url?.path == "/ocs/v2.php/apps/assistant/api/v1/task/30/output-file/120/download")
        #expect(file.contentType == "application/octet-stream")
    }

    @Test("An answer's attachment without any task is not found")
    func downloadWithoutTask() async {
        let mock = MockRequesting(body: Data())
        let attachment = AssistantAttachment(type: .audio, fileId: 120)
        await #expect(throws: RainmakerError.notFound) {
            try await makeServer(session: mock).downloadAssistantAttachment(attachment, of: message(role: .assistant, taskId: nil, attachment: attachment), to: makeDestination())
        }
        #expect(mock.requests.isEmpty)
    }

    @Test("A missing file is not found and leaves nothing behind")
    func downloadMissing() async {
        let mock = MockRequesting(string: #"{"ocs":{"meta":{"status":"failure","statuscode":404,"message":""},"data":{"message":"File not found"}}}"#, statusCode: 404)
        let destination = makeDestination()
        let attachment = AssistantAttachment(type: .audio, fileId: 115)
        await #expect(throws: RainmakerError.notFound) {
            try await makeServer(session: mock).downloadAssistantAttachment(attachment, of: message(role: .human, taskId: nil, attachment: attachment), to: destination)
        }
        #expect(FileManager.default.fileExists(atPath: destination.path) == false)
    }

    @Test("A download without force never replaces a file, also not one which appears meanwhile", arguments: [false, true])
    func downloadOntoFile(appearsMeanwhile: Bool) async throws {
        let folder = try makeFolder(appearsMeanwhile ? [:] : ["voice.mp3": "mine"])
        let destination = folder.appendingPathComponent("voice.mp3")

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let mock = MockRequesting { _ in
            try Data("mine".utf8).write(to: destination)
            return (Data("audio".utf8), 200, nil)
        }

        let attachment = AssistantAttachment(type: .audio, fileId: 115)
        await #expect(throws: RainmakerError.fileAlreadyExists(destination)) {
            try await makeServer(session: mock).downloadAssistantAttachment(attachment, of: message(role: .human, taskId: nil, attachment: attachment), to: destination)
        }

        // A file which is there from the start spares the request.
        #expect(mock.requests.count == (appearsMeanwhile ? 1 : 0))
        #expect(try text(of: destination) == "mine")
        #expect(try contents(of: folder) == ["voice.mp3"])
    }
}
