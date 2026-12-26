// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// About what the requests which answer within the OCS envelope do when something other than Nextcloud answers with success, such as the login page of a public network.
///
/// Every other request which decodes an answer has a test of its own for this beside its other tests.
///
@Suite("Unexpected Answers") struct UnexpectedAnswerTests {
    ///
    /// One request of ``Server`` with a name for the log of the tests.
    ///
    struct Request: Sendable, CustomTestStringConvertible {
        ///
        /// The name of the method which sends the request.
        ///
        let testDescription: String

        ///
        /// Sends the request.
        ///
        let send: @Sendable (Server) async throws -> Void
    }

    ///
    /// The requests under test.
    ///
    static let requests = [
        Request(testDescription: "capabilities") { _ = try await $0.capabilities() },
        Request(testDescription: "navigation") { _ = try await $0.navigation() },
        Request(testDescription: "notifications") { _ = try await $0.notifications() },
        Request(testDescription: "conversations") { _ = try await $0.conversations() },
        Request(testDescription: "collectives") { _ = try await $0.collectives() },
        Request(testDescription: "pages") { _ = try await $0.pages(inCollective: 1) },
        Request(testDescription: "activities") { _ = try await $0.activities() },
        Request(testDescription: "activityFilters") { _ = try await $0.activityFilters() },
    ]

    @Test("The page of another server is no answer", arguments: requests)
    func page(of request: Request) async throws {
        let session = MockRequesting(string: "<!DOCTYPE html><html><body>Welcome to our guest network</body></html>", headerFields: ["Content-Type": "text/html"])
        let server = try Server(address: #require(URL(string: "http://localhost/")), password: "admin", user: "admin", session: session, userAgent: "RainmakerTests")

        let error = await #expect(throws: RainmakerError.self) {
            try await request.send(server)
        }

        guard case .responseDecodingFailed = error else {
            Issue.record("Expected responseDecodingFailed, got \(String(describing: error))")
            return
        }
    }

    @Test("A navigation entry without an app does not spoil the others")
    func navigationWithoutApp() async throws {
        let link = #"{"id":"external_index1","order":80,"href":"https:\/\/example.com","icon":"","type":"link","name":"Wiki","active":false,"unread":0,"classes":"","default":false}"#
        let deck = #"{"id":"deck","app":"deck","order":10,"href":"\/apps\/deck\/","icon":"\/apps\/deck\/img\/deck.svg","type":"link","name":"Deck","active":false,"unread":0,"classes":"","default":false}"#
        let session = MockRequesting(string: #"{"ocs":{"meta":{"status":"ok","statuscode":200,"message":"OK"},"data":[\#(link),\#(deck)]}}"#)
        let items = try await Server(address: #require(URL(string: "http://localhost/")), password: "admin", user: "admin", session: session, userAgent: "RainmakerTests").navigation()

        #expect(items.map(\.app) == [nil, "deck"])
    }
}
