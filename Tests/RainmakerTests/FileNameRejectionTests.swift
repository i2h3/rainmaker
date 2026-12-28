// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import RainmakerTestServerTags
import Testing

///
/// About the names a server refuses, recorded against live servers to prove that they agree with ``FileNaming/violation(for:)`` and to pin how a refusal surfaces.
///
/// All names are in ASCII, because a fixture is filed under the percent-encoded name, which takes three bytes for each byte of every other letter and would soon be too long for the local file system. ``FileNamingTests`` covers the others.
///
@Suite("File Name Rejection") struct FileNameRejectionTests: ServerTesting {
    @Test("Server Agrees With Validator", arguments: ServerVersion.allCases)
    func serverAgreesWithValidator(_ serverVersion: ServerVersion) async throws {
        let server = try makeServer(serverVersion: serverVersion)
        let naming = try #require(try await server.capabilities().get(FileNaming.self))

        let expectations: [(name: String, violation: FileNameViolation?)] = [
            (".HTACCESS", .forbiddenName(".htaccess")),
            ("Report.PART", .forbiddenExtension(".part")),
            ("a\\b", .forbiddenCharacter("\\")),
            (String(repeating: "a", count: 251), .tooLong),
            (String(repeating: "a", count: 250), nil),
        ]

        // This is a loop rather than arguments of the test, so that the capabilities are recorded once.
        for (name, violation) in expectations {
            #expect(naming.violation(for: name) == violation)

            if violation == nil {
                try await server.createDirectory("/" + name)
            } else {
                await #expect(throws: RainmakerError.unexpectedStatus(code: 400)) {
                    try await server.createDirectory("/" + name)
                }
            }
        }
    }

    @Test("Refused Upload", arguments: ServerVersion.allCases)
    func refusedUpload(_ serverVersion: ServerVersion) async throws {
        let server = try makeServer(serverVersion: serverVersion)
        let folder = FileManager.default.temporaryDirectory.appendingCompatibility(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let file = folder.appendingCompatibility(component: "Upload.PART")
        try Data("content".utf8).write(to: file)

        await #expect(throws: RainmakerError.unexpectedStatus(code: 400)) {
            try await server.upload(file, to: "/", force: false, chunkSize: Server.defaultChunkSize)
        }
    }

    @Test("Refused Move", arguments: ServerVersion.allCases)
    func refusedMove(_ serverVersion: ServerVersion) async throws {
        let server = try makeServer(serverVersion: serverVersion)

        await #expect(throws: RainmakerError.unexpectedStatus(code: 400)) {
            try await server.move("/Readme.md", to: "/Readme.PART", overwrite: false)
        }
    }
}
