// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// Tests of the behaviour of a real `URLSession` which ``Server`` cleans up after a cancelled call in a task of its own for, and which ``SuspendingRequesting/init(suspending:through:)`` imitates.
///
@Suite("URLSession Cancellation")
struct URLSessionCancellationTests {
    @Test("Request From A Cancelled Task Fails At Once")
    func requestFromCancelledTask() async throws {
        let session: any Requesting = URLSession(configuration: .ephemeral)

        // Nothing listens on this port, so a request which is sent fails because of the connection.
        let address = try #require(URL(string: "http://127.0.0.1:9/"))

        let sending = Task {
            while Task.isCancelled == false {
                await Task.yield()
            }

            _ = try await session.data(for: URLRequest(url: address))
        }

        sending.cancel()

        let result = await sending.result
        let error = #expect(throws: URLError.self) {
            try result.get()
        }

        #expect(error?.code == .cancelled)
    }
}
