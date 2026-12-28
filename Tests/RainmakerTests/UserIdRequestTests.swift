// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// About which name a ``Server`` uses where when the login name of an account is not its identifier: requests authenticate with ``Server/user``, while ``Server/userId`` leads to the files, the trash bin and the uploads.
///
/// ``UserIdTests`` records the same against a live server.
///
@Suite("User ID Requests") struct UserIdRequestTests {
    let serverAddress = URL(string: "http://localhost/")!

    ///
    /// A server for an account which logs in with an email address.
    ///
    private func makeServer(userId: String? = "jane", session: any Requesting = MockRequesting(string: "", statusCode: 500)) -> Server {
        Server(address: serverAddress, password: "secret", user: "jane@example.com", userId: userId, session: session)
    }

    ///
    /// Everything of `server` which leads to something the account owns.
    ///
    private func roots(of server: Server) -> [String] {
        [server.webDAVPathPrefix, server.webDAVAddress.absoluteString, server.trashbinPathPrefix, server.trashbinAddress.absoluteString, server.trashbinRestoreAddress.absoluteString, server.uploadsAddress.absoluteString]
    }

    @Test("Roots Use The User ID")
    func rootsUseUserId() {
        #expect(roots(of: makeServer()) == roots(of: Server(address: serverAddress, password: "secret", user: "jane")))
    }

    @Test("Roots Fall Back To The Login Name")
    func rootsFallBackToLoginName() {
        #expect(roots(of: makeServer(userId: nil)) == [
            "/remote.php/dav/files/jane@example.com",
            "http://localhost/remote.php/dav/files/jane@example.com/",
            "/remote.php/dav/trashbin/jane@example.com/trash",
            "http://localhost/remote.php/dav/trashbin/jane@example.com/trash/",
            "http://localhost/remote.php/dav/trashbin/jane@example.com/restore/",
            "http://localhost/remote.php/dav/uploads/jane@example.com/",
        ])
    }

    @Test("Authentication Uses The Login Name")
    func authenticationUsesLoginName() throws {
        let request = try makeServer().makeWebDAVRequest(for: "Readme.md", method: .propfind)
        #expect(request.url?.absoluteString == "http://localhost/remote.php/dav/files/jane/Readme.md")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Basic \(Data("jane@example.com:secret".utf8).base64EncodedString())")
    }

    @Test("Listing Below The User ID")
    func listing() async throws {
        let root = "/remote.php/dav/files/jane/Documents/"
        let session = MockRequesting(string: multistatus([multistatusItem(root), multistatusItem(root + "Example.md")]), statusCode: 207)
        let items: [Item] = try await makeServer(session: session).enumerate(at: "/Documents", recursively: false)
        #expect(items.map(\.path) == ["/Documents/Example.md"])
        #expect(session.requests.map { $0.url?.path } == ["/remote.php/dav/files/jane/Documents"])
    }

    @Test("Move Destination Below The User ID")
    func moveDestination() async throws {
        let session = MockRequesting(string: "", statusCode: 201)
        try await makeServer(session: session).move("/Readme.md", to: "/Moved.md", overwrite: false)
        #expect(session.requests.map { $0.value(forHTTPHeaderField: "Destination") } == ["http://localhost/remote.php/dav/files/jane/Moved.md"])
    }
}
