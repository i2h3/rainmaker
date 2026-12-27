// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

#if os(macOS)
    import ArgumentParser
    import Foundation
    @testable import RainmakerCLI
    import Testing

    ///
    /// About which local item the `upload` and `download` commands take the path given to them for.
    ///
    @Suite("Local Arguments") struct URLLocalArgumentTests {
        @Test("A relative path with .. behind a symbolic link leads to the parent of the folder the link leads to, as it does for the system")
        func parentOfLinkedFolder() throws {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("URLLocalArgumentTests-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("Elsewhere/Target"), withIntermediateDirectories: true)

            defer {
                try? FileManager.default.removeItem(at: folder)
            }

            try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("Link"), withDestinationURL: folder.appendingPathComponent("Elsewhere/Target"))
            try Data("right".utf8).write(to: folder.appendingPathComponent("Elsewhere/Plan.txt"))
            try Data("wrong".utf8).write(to: folder.appendingPathComponent("Plan.txt"))

            // The path goes up to the root folder first, because the current directory of the tests must not change.
            let depth = FileManager.default.currentDirectoryPath.split(separator: "/").count
            let path = String(repeating: "../", count: depth) + folder.path.dropFirst() + "/Link/../Plan.txt"

            #expect(try String(contentsOf: URL(localArgument: path), encoding: .utf8) == "right")
        }

        @Test("An absolute path stays as it is, and ~ is the home directory", arguments: [("/bin/../Plan.txt", "/bin/../Plan.txt"), ("/\u{301}a.txt", "/\u{301}a.txt"), ("~/Plan.txt", NSHomeDirectory() + "/Plan.txt")])
        func absolutePath(argument: String, path: String) throws {
            #expect(try URL(localArgument: argument).path == path)

            // The current directory does not matter, so nor does it when the system cannot tell it.
            #expect(try URL(localArgument: argument, in: "").path == path)
        }

        @Test("A relative path is refused when the system cannot tell the current directory, rather than taken for one of the root folder", arguments: ["Trip", ".", "../Trip"])
        func missingCurrentDirectory(argument: String) {
            #expect(throws: ValidationError.self) {
                try URL(localArgument: argument, in: "")
            }
        }
    }
#endif
