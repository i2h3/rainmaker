// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// The requests of the unified search and how it maps the answers, against a mocked session with bodies as Nextcloud answers.
///
/// ``SearchTests`` records the same against live servers.
///
@Suite("Search Requests") struct SearchRequestTests {
    ///
    /// A server with a port and in a subfolder of its host, which the paths it sends contain already.
    ///
    private func makeServer(password: String? = "secret", session: any Requesting) -> Server {
        Server(address: URL(string: "https://cloud.example.com:8443/nextcloud/")!, password: password, user: "jane", session: session)
    }

    ///
    /// The answer of a provider with the given results.
    ///
    private func answer(entries: String) -> String {
        #"{"ocs":{"meta":{"status":"ok","statuscode":200,"message":"OK"},"data":{"name":"Files","isPaginated":true,"entries":\#(entries),"cursor":25}}}"#
    }

    @Test("Lists The Providers")
    func providers() async throws {
        let mock = MockRequesting(string: #"{"ocs":{"meta":{"status":"ok","statuscode":200,"message":"OK"},"data":[{"id":"talk-message","appId":"spreed","name":"Messages","icon":"/nextcloud/apps/spreed/img/app.svg","order":15,"isExternalProvider":false,"triggers":["talk-message"],"filters":{"term":"string"},"inAppSearch":false},{"id":"web","appId":"web","name":"Web","icon":"","order":99,"isExternalProvider":true,"triggers":["web"],"filters":[],"inAppSearch":false},{"id":"files","appId":"files","name":"Files","icon":"https://cdn.example.com/files.svg","order":100,"triggers":["files"],"filters":{"term":"string"},"inAppSearch":false}]}}"#)
        let providers = try await makeServer(session: mock).searchProviders()

        #expect(mock.requests.map { $0.url?.absoluteString } == ["https://cloud.example.com:8443/nextcloud/ocs/v2.php/search/providers"])
        #expect(providers == [
            SearchProvider(id: "talk-message", app: "spreed", name: "Messages", icon: URL(string: "https://cloud.example.com:8443/nextcloud/apps/spreed/img/app.svg")),
            SearchProvider(id: "web", app: "web", name: "Web", isExternal: true),
            SearchProvider(id: "files", app: "files", name: "Files", icon: URL(string: "https://cdn.example.com/files.svg")),
        ])
    }

    @Test("Sends The Term As Given")
    func request() async throws {
        let mock = MockRequesting(string: answer(entries: "[]"))
        let results = try await makeServer(session: mock).search("Q&A + 50% #1", in: "talk-message", limit: 5)

        #expect(results.isEmpty)
        #expect(mock.requests.map { $0.url?.absoluteString } == ["https://cloud.example.com:8443/nextcloud/ocs/v2.php/search/providers/talk-message/search?term=Q%26A%20%2B%2050%25%20%231&limit=5"])
        #expect(mock.requests.first?.value(forHTTPHeaderField: "OCS-APIRequest") == "true")
    }

    @Test("Completes The Addresses")
    func results() async throws {
        let mock = MockRequesting(string: answer(entries: #"[{"thumbnailUrl":"https:\/\/cloud.example.com:8443\/nextcloud\/core\/preview?x=32&y=32&fileId=72","title":"Readme.md","subline":"in Templates","resourceUrl":"https:\/\/cloud.example.com:8443\/nextcloud\/f\/72","icon":"\/nextcloud\/text.svg","rounded":false,"attributes":{"fileId":"72","path":"\/Templates\/Readme.md"}},{"thumbnailUrl":"\/nextcloud\/apps\/mail\/api\/avatars\/image\/jane@example.com","title":"admin","subline":"","resourceUrl":"\/nextcloud\/f\/72","icon":"icon-comment","rounded":true,"attributes":[]},{"thumbnailUrl":"","title":"Message","subline":"","resourceUrl":"\/nextcloud\/call\/n3xtc10ud#message_12","icon":"","rounded":false,"attributes":[]},{"thumbnailUrl":"","title":"Encoded","subline":"","resourceUrl":"\/nextcloud\/apps\/collectives\/Our%20Team","icon":"","rounded":false,"attributes":[]},{"thumbnailUrl":"","title":"Not encoded","subline":"","resourceUrl":"\/nextcloud\/apps\/collectives\/Our Team","icon":"","rounded":false,"attributes":[]},{"thumbnailUrl":"","title":"Nowhere","subline":"","resourceUrl":"","icon":"","rounded":false,"attributes":[]}]"#))
        let results = try await makeServer(session: mock).search("readme", in: "files")

        #expect(mock.requests.first?.url?.query == "term=readme&limit=25")
        #expect(results == [
            SearchResult(title: "Readme.md", subtitle: "in Templates", address: URL(string: "https://cloud.example.com:8443/nextcloud/f/72"), thumbnail: URL(string: "https://cloud.example.com:8443/nextcloud/core/preview?x=32&y=32&fileId=72"), attributes: ["fileId": "72", "path": "/Templates/Readme.md"]),
            SearchResult(title: "admin", address: URL(string: "https://cloud.example.com:8443/nextcloud/f/72"), thumbnail: URL(string: "https://cloud.example.com:8443/nextcloud/apps/mail/api/avatars/image/jane@example.com")),
            SearchResult(title: "Message", address: URL(string: "https://cloud.example.com:8443/nextcloud/call/n3xtc10ud#message_12")),
            SearchResult(title: "Encoded", address: URL(string: "https://cloud.example.com:8443/nextcloud/apps/collectives/Our%20Team")),
            SearchResult(title: "Not encoded", address: URL(string: "https://cloud.example.com:8443/nextcloud/apps/collectives/Our%20Team")),
            SearchResult(title: "Nowhere"),
        ])
    }

    @Test("Reports Refusals", arguments: [400, 401, 500])
    func refusal(statusCode: Int) async {
        let server = makeServer(session: MockRequesting(string: #"{"ocs":{"meta":{"status":"failure","statuscode":996,"message":"Internal Server Error\n"},"data":[]}}"#, statusCode: statusCode))

        await #expect(throws: RainmakerError.unexpectedStatus(code: statusCode)) {
            try await server.searchProviders()
        }

        await #expect(throws: RainmakerError.unexpectedStatus(code: statusCode)) {
            try await server.search("readme", in: "nowhere")
        }
    }

    @Test("Rejects Another Page")
    func otherPage() async {
        let server = makeServer(session: MockRequesting(string: "<html></html>"))

        await #expect {
            try await server.search("readme", in: "files")
        } throws: { error in
            guard case RainmakerError.responseDecodingFailed = error else {
                return false
            }

            return true
        }
    }

    @Test("Cancelling The Task Cancels The Request")
    func cancellation() async throws {
        let session = SuspendingRequesting(answering: 0, through: MockRequesting(string: answer(entries: "[]")))
        let server = makeServer(session: session)

        let search = Task {
            try await server.search("readme", in: "files")
        }

        #expect(try await eventually { session.suspendedCount == 1 })
        search.cancel()

        let result = await search.result

        #expect(throws: URLError.self) {
            try result.get()
        }

        #expect(try await eventually { session.suspendedCount == 0 })
    }

    @Test("Requires Credentials")
    func credentials() async {
        let mock = MockRequesting(string: "")
        let server = makeServer(password: nil, session: mock)

        await #expect(throws: RainmakerError.credentialsRequired) {
            try await server.searchProviders()
        }

        await #expect(throws: RainmakerError.credentialsRequired) {
            try await server.search("readme", in: "files")
        }

        #expect(mock.requests.isEmpty)
    }
}
