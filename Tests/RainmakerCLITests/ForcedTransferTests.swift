// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import ArgumentParser
@testable import RainmakerCLI
import Testing

///
/// About what the `upload` and `download` commands demand before they replace anything with ``Upload/force`` and ``Download/force``.
///
@Suite("Forced Transfers") struct ForcedTransferTests {
    ///
    /// The arguments every transfer needs.
    ///
    private let arguments = ["--host", "http://localhost", "--user", "admin", "--password", "admin", "--source", "Trip"]

    @Test("A forced transfer has to name its destination, because everything else there is deleted", arguments: ["upload", "download"])
    func destination(command: String) throws {
        let error = try #require(throws: (any Error).self) {
            try Rainmaker.parseAsRoot([command] + arguments + ["--force"])
        }

        #expect(Rainmaker.message(for: error).contains("--force requires --destination"))

        for accepted in [[], ["--destination", "Backup"], ["--destination", "Backup", "--force"]] {
            #expect(throws: Never.self) {
                try Rainmaker.parseAsRoot([command] + arguments + accepted)
            }
        }
    }
}
