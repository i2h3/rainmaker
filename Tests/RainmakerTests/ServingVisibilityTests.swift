// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
import Rainmaker
import Testing

///
/// Proves that ``Serving`` and the conformance of ``Server`` to it are visible outside the module.
///
/// This file deliberately imports ``Rainmaker`` without `@testable`: a downstream project can only fake a server in its own tests when the protocol and the conformance are public, which is the requirement Maracaibo R2 exists for. Every other test file uses `@testable import Rainmaker` and therefore cannot prove this.
///
@Suite("Serving Visibility") struct ServingVisibilityTests {
    @Test("Server Is Usable Through The Public Serving Protocol")
    func serverConformsPublicly() throws {
        let server: any Serving = try Server(address: #require(URL(string: "http://localhost/")))

        #expect(server is Server)
    }
}
