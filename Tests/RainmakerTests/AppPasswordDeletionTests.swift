// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
import Rainmaker
import Testing

///
/// About how ``Server/deleteAppPassword()`` ends a session on the server, which no fixture covers, because the recordings authenticate with the password of the account rather than with an app password.
///
@Suite("App Password Deletion") struct AppPasswordDeletionTests {
    @Test("The app password of the request is deleted")
    func request() async throws {
        let session = MockRequesting(string: #"{"ocs":{"meta":{"status":"ok","statuscode":200,"message":"OK"},"data":[]}}"#)
        try await Server(address: #require(URL(string: "http://localhost/cloud")), password: "secret", user: "admin", session: session).deleteAppPassword()

        #expect(session.requests.count == 1)
        #expect(session.requests.first?.httpMethod == "DELETE")
        #expect(session.requests.first?.url?.path == "/cloud/ocs/v2.php/core/apppassword")
        #expect(session.requests.first?.value(forHTTPHeaderField: "Authorization") == "Basic \(Data("admin:secret".utf8).base64EncodedString())")
    }

    @Test("A refusal is reported, so that the caller knows that the password may still work", arguments: [401, 403, 500])
    func refusal(statusCode: Int) async throws {
        let server = try Server(address: #require(URL(string: "http://localhost/")), password: "secret", user: "admin", session: MockRequesting(string: "", statusCode: statusCode))

        await #expect(throws: RainmakerError.unexpectedStatus(code: statusCode)) {
            try await server.deleteAppPassword()
        }
    }

    @Test("Nothing is sent without credentials")
    func credentialsRequired() async {
        let session = MockRequesting(string: "")

        await #expect(throws: RainmakerError.credentialsRequired) {
            try await Server(address: URL(string: "http://localhost/")!, session: session).deleteAppPassword()
        }

        #expect(session.requests.isEmpty)
    }
}
