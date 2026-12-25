// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// About how ``Server/exchangeOneTimeToken()`` builds the exchange request and maps the statuses and bodies a server answers with onto the permanent app password and ``RainmakerError``.
///
/// These tests deliberately do not use the fixture tree: a capturing ``MockRequesting`` feeds canned answers and proves how the request is built, the way ``LoginRequestTests`` does for the login flow.
///
@Suite("One-Time Token Exchange") struct OneTimeTokenExchangeTests {
    ///
    /// The address of the server the tests exchange the token on.
    ///
    let serverAddress = URL(string: "http://localhost/")!

    ///
    /// A response body with the permanent app password as a Nextcloud server sends it inside the OCS envelope.
    ///
    let exchangePayload = #"{"ocs":{"meta":{"status":"ok","statuscode":200,"message":"OK"},"data":{"apppassword":"permanentAppPassword"}}}"#

    ///
    /// Build a server whose session is the given mock and which authenticates with the login name and the one-time token, as a client exchanging a scanned token does.
    ///
    private func makeServer(session: any Requesting, user: String? = "admin", password: String? = "oneTimeToken") -> Server {
        Server(address: serverAddress, password: password, user: user, session: session, userAgent: "RainmakerTests")
    }

    @Test("Exchange Returns The Permanent App Password")
    func exchangeReturnsPassword() async throws {
        let session = MockRequesting(string: exchangePayload)
        let password = try await makeServer(session: session).exchangeOneTimeToken()
        let request = try #require(session.requests.first)

        #expect(password == "permanentAppPassword")
        #expect(session.requests.count == 1)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.path == "/ocs/v2.php/core/getapppassword-onetime")
        #expect(request.value(forHTTPHeaderField: "OCS-APIRequest") == "true")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Basic \(Data("admin:oneTimeToken".utf8).base64EncodedString())")
    }

    @Test("Exchange With A Used Token Or An App Password Reports The Rejection", arguments: [401, 403])
    func exchangeWithRejectedToken(statusCode: Int) async {
        let session = MockRequesting(string: "", statusCode: statusCode)

        await #expect(throws: RainmakerError.oneTimeTokenRejected) {
            _ = try await makeServer(session: session).exchangeOneTimeToken()
        }
    }

    @Test("Exchange On A Missing Endpoint Is Not Found")
    func exchangeOnMissingEndpoint() async {
        let session = MockRequesting(string: "", statusCode: 404)

        await #expect(throws: RainmakerError.notFound) {
            _ = try await makeServer(session: session).exchangeOneTimeToken()
        }
    }

    @Test("Exchange On A Failing Server Reports The Status")
    func exchangeOnFailingServer() async {
        let session = MockRequesting(string: "", statusCode: 500)

        await #expect(throws: RainmakerError.unexpectedStatus(code: 500)) {
            _ = try await makeServer(session: session).exchangeOneTimeToken()
        }
    }

    @Test("Exchange Without Credentials Requires Credentials")
    func exchangeWithoutCredentials() async {
        let session = MockRequesting(string: exchangePayload)

        await #expect(throws: RainmakerError.credentialsRequired) {
            _ = try await makeServer(session: session, user: nil, password: nil).exchangeOneTimeToken()
        }

        #expect(session.requests.isEmpty)
    }

    @Test("Exchange With An OCS Failure Reports The OCS Status")
    func exchangeWithOCSFailure() async {
        let payload = #"{"ocs":{"meta":{"status":"failure","statuscode":403,"message":"could not get one-time app password"},"data":{"apppassword":"unused"}}}"#
        let session = MockRequesting(string: payload)

        await #expect(throws: RainmakerError.responseDecodingFailed(reason: "OCS request failed (403): could not get one-time app password")) {
            _ = try await makeServer(session: session).exchangeOneTimeToken()
        }
    }
}
