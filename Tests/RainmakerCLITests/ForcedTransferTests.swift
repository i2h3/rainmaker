// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

#if os(macOS)
    import ArgumentParser
    @testable import RainmakerCLI
    import Testing

    ///
    /// About which paths the `upload` and `download` commands demand before they transfer anything, above all with ``Upload/force`` and ``Download/force``.
    ///
    @Suite("Forced Transfers") struct ForcedTransferTests {
        ///
        /// The arguments every transfer needs, except for its source.
        ///
        private let arguments = ["--host", "http://localhost", "--user", "admin", "--password", "admin"]

        @Test("A forced transfer has to name its destination, because everything else there is deleted", arguments: ["upload", "download"])
        func destination(command: String) throws {
            let arguments = [command] + arguments + ["--source", "Trip"]

            // An unset variable of a script leaves an empty path.
            for refused in [["--force"], ["--destination", "", "--force"]] {
                let error = try #require(throws: (any Error).self) {
                    try Rainmaker.parseAsRoot(arguments + refused)
                }

                #expect(Rainmaker.message(for: error).contains("--force requires --destination"))
            }

            for accepted in [[], ["--destination", "Backup"], ["--destination", "Backup", "--force"], ["--destination", "/", "--force"]] {
                #expect(throws: Never.self) {
                    try Rainmaker.parseAsRoot(arguments + accepted)
                }
            }
        }

        @Test("A transfer refuses an empty source, which would stand for the current folder or the whole account", arguments: ["upload", "download"], [[], ["--force"]])
        func emptySource(command: String, force: [String]) throws {
            let error = try #require(throws: (any Error).self) {
                try Rainmaker.parseAsRoot([command] + arguments + ["--source", "", "--destination", "Backup"] + force)
            }

            #expect(Rainmaker.message(for: error).contains("--source must not be empty"))
        }

        @Test("An upload names the whole path of a file it cannot send, because many files of a folder may share a name")
        func pathOfRefusedFile() async throws {
            // The device is refused before the first request.
            let command = try Upload.parse(arguments + ["--source", "/dev/null"])

            let error = try await #require(throws: (any Error).self) {
                try await command.run()
            }

            #expect(Rainmaker.message(for: error).contains("/dev/null"))
        }
    }
#endif
