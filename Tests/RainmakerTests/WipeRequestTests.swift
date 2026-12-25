// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// About how ``Server/isWipeRequested()`` and ``Server/confirmWipe()`` build their requests and tell the answers of Nextcloud from those of anything else.
///
/// These tests deliberately do not use the fixture tree: an app password can only be marked for wiping in the web interface, so a capturing ``MockRequesting`` feeds the answers which Nextcloud 35.0.4 was seen to give.
///
@Suite("Wipe Requests") struct WipeRequestTests {
    ///
    /// The page of a public network which wants its users to log in, which answers every request.
    ///
    private let portalPage = "<!DOCTYPE html><html><body>Welcome to our network</body></html>"

    ///
    /// Build a server below a subfolder which authenticates with an app password and receives the given answer.
    ///
    private func makeServer(answering body: String, statusCode: Int = 200) -> (server: Server, session: MockRequesting) {
        let session = MockRequesting(string: body, statusCode: statusCode)

        return (Server(address: URL(string: "http://localhost/cloud")!, password: "secret", user: "admin", session: session, userAgent: "RainmakerTests"), session)
    }

    @Test("A Demanded Wipe Is Reported")
    func requested() async throws {
        let (server, session) = makeServer(answering: #"{"wipe":true}"#)

        #expect(try await server.isWipeRequested())

        let request = try #require(session.requests.first)

        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/cloud/index.php/core/wipe/check")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        #expect(request.httpBody.map { String(decoding: $0, as: UTF8.self) } == "token=secret")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test("A Wipe Is Confirmed")
    func confirmed() async throws {
        let (server, session) = makeServer(answering: "[]")

        #expect(try await server.confirmWipe())
        #expect(session.requests.first?.url?.path == "/cloud/index.php/core/wipe/success")
        #expect(session.requests.first?.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test("An App Password Which Is Not Marked Demands No Wipe")
    func notRequested() async throws {
        let (server, _) = makeServer(answering: "[]", statusCode: 404)

        #expect(try await server.isWipeRequested() == false)
        #expect(try await server.confirmWipe() == false)
    }

    @Test("Anything But Nextcloud Neither Demands Nor Confirms A Wipe", arguments: [200, 404, 429, 503])
    func otherAnswers(statusCode: Int) async {
        let (server, _) = makeServer(answering: portalPage, statusCode: statusCode)

        await #expect(throws: RainmakerError.self) {
            _ = try await server.isWipeRequested()
        }

        await #expect(throws: RainmakerError.self) {
            try await server.confirmWipe()
        }
    }

    @Test("Without An App Password Nothing Is Sent")
    func withoutCredentials() async {
        let session = MockRequesting(string: #"{"wipe":true}"#)

        await #expect(throws: RainmakerError.credentialsRequired) {
            _ = try await Server(address: URL(string: "http://localhost/")!, session: session).isWipeRequested()
        }

        #expect(session.requests.isEmpty)
    }
}
