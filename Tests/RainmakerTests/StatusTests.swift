// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// About how ``Server/status()`` maps the statuses and bodies a server answers with onto ``ServerStatus`` and ``RainmakerError``.
///
/// These tests deliberately do not use the fixture tree: a capturing ``MockRequesting`` feeds canned answers and proves how the request is built, the way ``LoginRequestTests`` does for the login flow.
///
@Suite("Status") struct StatusTests {
    ///
    /// The address of the server the tests fetch the status from.
    ///
    let serverAddress = URL(string: "http://localhost/")!

    ///
    /// A response body with the status as a Nextcloud server sends it from `status.php`.
    ///
    let statusPayload = #"{"installed":true,"maintenance":false,"needsDbUpgrade":false,"version":"33.0.3.2","versionstring":"33.0.3","edition":"","productname":"Nextcloud","extendedSupport":false}"#

    ///
    /// A response body as a web server which is not Nextcloud answers with.
    ///
    let htmlPayload = "<!DOCTYPE html><html><head><title>Welcome</title></head><body>It works!</body></html>"

    ///
    /// Build a server without credentials whose session is the given mock, as the status needs no credentials.
    ///
    private func makeServer(session: any Requesting) -> Server {
        Server(address: serverAddress, session: session, userAgent: "RainmakerTests")
    }

    @Test("Status Returns The Server Status")
    func statusReturnsStatus() async throws {
        let session = MockRequesting(string: statusPayload)
        let status = try await makeServer(session: session).status()
        let request = try #require(session.requests.first)

        #expect(session.requests.count == 1)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/status.php")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(status == ServerStatus(isInstalled: true, isInMaintenance: false, needsDatabaseUpgrade: false, version: "33.0.3", productName: "Nextcloud"))
    }

    @Test("Status Reports Maintenance And An Upgrade Need")
    func statusReportsMaintenance() async throws {
        let payload = #"{"installed":true,"maintenance":true,"needsDbUpgrade":true,"version":"33.0.3.2","versionstring":"33.0.3","edition":"","productname":"Nextcloud","extendedSupport":false}"#
        let session = MockRequesting(string: payload)
        let status = try await makeServer(session: session).status()

        #expect(status.isInMaintenance)
        #expect(status.needsDatabaseUpgrade)
    }

    @Test("Status On A Failing Server Reports The Status")
    func statusOnFailingServer() async {
        let session = MockRequesting(string: "", statusCode: 500)

        await #expect(throws: RainmakerError.unexpectedStatus(code: 500)) {
            _ = try await makeServer(session: session).status()
        }
    }

    @Test("Status On Something Other Than Nextcloud Fails To Decode")
    func statusOnHTML() async {
        let session = MockRequesting(string: htmlPayload, headerFields: ["Content-Type": "text/html"])

        await #expect(throws: RainmakerError.responseDecodingFailed(reason: "The server did not answer with a status, so it is probably not a Nextcloud server.")) {
            _ = try await makeServer(session: session).status()
        }
    }
}
