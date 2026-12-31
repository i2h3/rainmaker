// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import RainmakerTestServerTags
import Testing

///
/// About an account which logs in with its email address, recorded against live servers to prove that they accept it and find the files of the account by its identifier.
///
/// `FixtureProvisioner` seeds the account `bob` with the email address and the password used here. ``UserIdRequestTests`` covers the requests themselves.
///
@Suite("User ID") struct UserIdTests: ServerTesting {
    ///
    /// The password `FixtureProvisioner` creates the account with, which exists in the containers of a recording only.
    ///
    private let password = "8D0A7F5C-6C0B-4E0E-9E5B-0B6A1C3F2D41" + "F2B7C9E4-3A5D-4F18-8C6E-7D9012AB34CD"

    @Test("Files Root By User ID", arguments: ServerVersion.allCases)
    func filesRootByUserId(_ serverVersion: ServerVersion) async throws {
        let server = try makeServer(user: "bob@example.com", password: password, serverVersion: serverVersion)
        let user = try await server.currentUser()
        #expect(user.id == "bob")

        // The server repeats the address it was asked for, which tells that the request named the account by its identifier.
        let root = try await makeServer(user: "bob@example.com", userId: user.id, password: password, serverVersion: serverVersion).info("/")
        #expect(root.path == "/")
        #expect(root.href.lastPathComponent == "bob")

        // Some releases also look up an account of their own by its email address, so that the login name happens to lead to its files.
        if [.v32_0_11, .v33_0_5, .v34_0_0].contains(serverVersion) {
            #expect(try await server.info("/").path == "/")
        } else {
            await #expect(throws: RainmakerError.notFound) {
                try await server.info("/")
            }
        }
    }
}
