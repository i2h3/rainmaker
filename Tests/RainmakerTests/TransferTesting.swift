// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
import Rainmaker

///
/// What the suites about transfers of files and folders share: a ``Server`` with a double for its session, and local folders to transfer from and to.
///
protocol TransferTesting {}

extension TransferTesting {
    ///
    /// Create a server which sends every request through `session`, such as a ``MockRequesting`` answered by a ``MemoryWebDAV``.
    ///
    func makeServer(session: any Requesting) -> Server {
        Server(address: URL(string: "http://localhost/")!, password: "admin", user: "admin", session: session, userAgent: "RainmakerTests")
    }

    ///
    /// Write files with the given texts into a new folder in the temporary directory, which the test removes again.
    ///
    func makeFolder(_ files: [String: String] = [:]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TransferTesting-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        for (path, text) in files {
            let file = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }

        return folder
    }

    ///
    /// The relative paths of everything in a local folder, without following symbolic links.
    ///
    func contents(of folder: URL) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: folder.path).sorted()
    }

    ///
    /// The text of a local file.
    ///
    func text(of file: URL) throws -> String {
        try String(decoding: Data(contentsOf: file), as: UTF8.self)
    }

    ///
    /// Set the modification date of a local file to the given number of seconds since 1970.
    ///
    func setModification(of file: URL, to seconds: TimeInterval) throws {
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: seconds)], ofItemAtPath: file.path)
    }

    ///
    /// The modification date of a local file.
    ///
    func modification(of file: URL) throws -> Date {
        try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date ?? .distantPast
    }

    ///
    /// Create the path `Link/../Output` in a folder which contains `Elsewhere`.
    ///
    /// The link leads to a folder in `Elsewhere`, so the system takes the path for `Elsewhere/Output`, while its text could be taken for `Output` right in the folder.
    ///
    func makePathThroughLink(in folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Elsewhere/Target"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("Link"), withDestinationURL: folder.appendingPathComponent("Elsewhere/Target"))
        return URL(fileURLWithPath: folder.path + "/Link/../Output")
    }

    ///
    /// The method and the path in the account's files of every request which was sent to change something, with every `.` and `..` resolved as the server does it.
    ///
    func changes(in session: MockRequesting) -> [String] {
        session.requests.filter { ["PROPFIND", "GET"].contains($0.httpMethod) == false }.map { "\($0.httpMethod ?? "") \(($0.url?.standardized.path ?? "").dropFirst("/remote.php/dav/files/admin".count))" }
    }
}
