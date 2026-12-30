// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import RainmakerTestServerTags
import Testing

///
/// About the unified search of the server, recorded against live servers. ``SearchRequestTests`` covers the requests and the shapes which the providers of a fresh server do not send.
///
@Suite("Search") struct SearchTests: ServerTesting {
    @Test("Providers", arguments: ServerVersion.allCases)
    func providers(_ serverVersion: ServerVersion) async throws {
        let providers = try await makeServer(serverVersion: serverVersion).searchProviders()

        // The names are in the language of the Mac which recorded the fixture.
        let files = try #require(providers.first { $0.id == "files" })
        #expect(files.app == "files")
        #expect(files.name.isEmpty == false)
        #expect(files.icon?.host == "localhost")
        #expect(files.icon?.path == "/apps/files/img/app.svg")

        // The notes app and Talk are installed on the recording containers on demand.
        #expect(providers.contains { $0.id == "notes" && $0.app == "notes" })
        #expect(providers.contains { $0.id == "talk-message" && $0.app == "spreed" })
        #expect(providers.allSatisfy { $0.isExternal == false })
    }

    @Test("Files", arguments: ServerVersion.allCases)
    func files(_ serverVersion: ServerVersion) async throws {
        let results = try await makeServer(serverVersion: serverVersion).search("frog", in: "files", limit: 25)
        let frog = try #require(results.first)
        let fileId = try #require(frog.attributes["fileId"])

        #expect(results.count == 1)
        #expect(frog.title == "Frog.jpg")
        #expect(frog.attributes["path"] == "/Photos/Frog.jpg")
        #expect(frog.address?.absoluteString.hasSuffix("/f/\(fileId)") == true)
        #expect(frog.address?.host == "localhost")
    }

    @Test("Notes", arguments: ServerVersion.allCases)
    func notes(_ serverVersion: ServerVersion) async throws {
        let results = try await makeServer(serverVersion: serverVersion).search("pancakes", in: "notes", limit: 25)

        #expect(results.map(\.title) == ["Pancakes"])
        #expect(results.first?.address?.absoluteString.contains("/apps/notes/note/") == true)
        #expect(results.first?.attributes.isEmpty == true)
    }

    @Test("Blank Term", arguments: ServerVersion.allCases)
    func blankTerm(_ serverVersion: ServerVersion) async throws {
        let server = try makeServer(serverVersion: serverVersion)

        await #expect(throws: RainmakerError.unexpectedStatus(code: 400)) {
            try await server.search(" ", in: "files", limit: 25)
        }
    }

    @Test("Unknown Provider", arguments: ServerVersion.allCases)
    func unknownProvider(_ serverVersion: ServerVersion) async throws {
        let server = try makeServer(serverVersion: serverVersion)

        await #expect(throws: RainmakerError.unexpectedStatus(code: 500)) {
            try await server.search("frog", in: "nowhere", limit: 25)
        }
    }
}
