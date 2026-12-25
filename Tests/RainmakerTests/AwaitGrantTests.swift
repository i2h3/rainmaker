// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// About the shared polling loop ``Server/awaitGrant(of:interval:deadline:)``: that it polls until the user grants the flow, that it gives up at the deadline, that an error ends it only when it is the answer to the first poll, and that cancelling the calling task cancels it.
///
/// These tests deliberately do not use the fixture tree: a capturing ``MockRequesting`` answers the polls with canned pending and granted responses, and a ``SuspendingRequesting`` proves the cancellation, the way ``LoginRequestTests`` does for a single poll.
///
@Suite("Awaiting A Grant") struct AwaitGrantTests {
    ///
    /// The address of the server the tests poll on.
    ///
    let serverAddress = URL(string: "http://localhost/")!

    ///
    /// The login flow the tests await the grant of.
    ///
    let flow = LoginFlow(endpoint: URL(string: "http://localhost/index.php/login/v2/poll")!, entry: URL(string: "http://localhost/index.php/login/v2/flow/loginToken456")!, token: "pollToken123")

    ///
    /// A response body with the credentials of a completed login flow as a Nextcloud server sends them.
    ///
    let resultPayload = #"{"server":"http:\/\/localhost","loginName":"admin","appPassword":"secret"}"#

    ///
    /// Build a server without credentials whose session is the given mock, as a client awaiting a grant has no credentials yet.
    ///
    private func makeServer(session: any Requesting) -> Server {
        Server(address: serverAddress, session: session, userAgent: "RainmakerTests")
    }

    ///
    /// Build a session which answers `pendingCount` polls as pending and the next one with the grant, unless `disturb` throws for the number of a poll.
    ///
    private func makeSession(pendingCount: Int = 2, disturb: @escaping @Sendable (Int) throws -> Void = { _ in }) -> MockRequesting {
        let answerCount = LockedValue(0)
        let resultPayload = resultPayload

        return MockRequesting { _ in
            let count = answerCount.withValue { count in
                count += 1
                return count
            }

            try disturb(count)

            if count <= pendingCount {
                return (Data("[]".utf8), 404, nil)
            }

            return (Data(resultPayload.utf8), 200, nil)
        }
    }

    @Test("Awaiting Returns The Grant After Pending Answers")
    func awaitReturnsGrantAfterPending() async throws {
        let session = makeSession()
        let result = try await makeServer(session: session).awaitGrant(of: flow, interval: 0.001, deadline: 30)

        #expect(result.name == "admin")
        #expect(result.password == "secret")
        #expect(session.requests.count == 3)
    }

    @Test("Awaiting With Default Interval And Deadline Returns An Immediate Grant")
    func awaitWithDefaults() async throws {
        let session = MockRequesting(string: resultPayload)
        let result = try await makeServer(session: session).awaitGrant(of: flow)

        #expect(result.password == "secret")
        #expect(session.requests.count == 1)
    }

    @Test("Awaiting Throws When The Deadline Elapses")
    func awaitTimesOut() async {
        let session = MockRequesting(string: "[]", statusCode: 404)

        await #expect(throws: RainmakerError.loginFlowTimedOut) {
            _ = try await makeServer(session: session).awaitGrant(of: flow, interval: 0.001, deadline: 0.05)
        }
    }

    @Test("Awaiting Ends On An Error Of The First Poll")
    func awaitEndsOnFirstError() async {
        let session = MockRequesting(string: "", statusCode: 503)

        await #expect(throws: RainmakerError.unexpectedStatus(code: 503)) {
            _ = try await makeServer(session: session).awaitGrant(of: flow, interval: 0.001, deadline: 30)
        }

        // The error ends the loop instead of being mistaken for a pending flow, so exactly one request was sent.
        #expect(session.requests.count == 1)
    }

    @Test("Awaiting Outlives Errors After The First Answer", arguments: [URLError(.networkConnectionLost), URLError(.notConnectedToInternet), RainmakerError.unexpectedStatus(code: 503)] as [any Error])
    func awaitOutlivesLaterErrors(error: any Error) async throws {
        let session = makeSession { if $0 == 2 { throw error } }
        let result = try await makeServer(session: session).awaitGrant(of: flow, interval: 0.001, deadline: 30)

        #expect(result.password == "secret")
        #expect(session.requests.count == 3)
    }

    @Test("Awaiting Polls Once More After The Deadline")
    func awaitPollsAfterDeadline() async throws {
        // The deadline elapses while the loop waits for the second poll, which brings the grant.
        let result = try await makeServer(session: makeSession(pendingCount: 1)).awaitGrant(of: flow, interval: 0.2, deadline: 0.1)

        #expect(result.password == "secret")
    }

    @Test("Cancelling Awaiting Ends A Later Poll As Well")
    func cancelLaterPoll() async throws {
        let session = SuspendingRequesting(answering: 2, through: MockRequesting(string: "[]", statusCode: 404))
        let server = makeServer(session: session)

        let granting = Task {
            try await server.awaitGrant(of: flow, interval: 0.001, deadline: 3600)
        }

        #expect(try await eventually { session.suspendedCount == 1 })

        granting.cancel()

        let result = await granting.result

        #expect(throws: (any Error).self) {
            try result.get()
        }

        // The error which only says that the caller cancelled was not mistaken for a lost connection.
        #expect(session.receivedCount == 3)
    }

    @Test("Cancelling Awaiting Cancels The Loop")
    func cancelAwait() async throws {
        let session = SuspendingRequesting(answering: 0, through: MockRequesting(string: "[]", statusCode: 404))
        let server = makeServer(session: session)

        let granting = Task {
            try await server.awaitGrant(of: flow, interval: 0.01, deadline: 3600)
        }

        // The request runs within the calling task, so a login sheet which is dismissed stops the loop at once.
        #expect(try await eventually { session.suspendedCount == 1 })

        granting.cancel()

        let result = await granting.result

        #expect(throws: URLError.self) {
            try result.get()
        }

        #expect(try await eventually { session.suspendedCount == 0 })
    }
}
