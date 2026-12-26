// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
import Rainmaker
import Testing

///
/// About what the transfer of a folder replaces and deletes where the recorded fixtures cannot tell: when it is cancelled, when the destination is written in another way, when an item was renamed only in the case of its letters or changed its kind, when an item cannot be deleted, and when the folder holds symbolic links.
///
@Suite("Folder Transfer Requests") struct FolderTransferRequestTests {
    ///
    /// Create a server which sends every request through `session`.
    ///
    private func makeServer(session: any Requesting) -> Server {
        Server(address: URL(string: "http://localhost/")!, password: "admin", user: "admin", session: session, userAgent: "RainmakerTests")
    }

    ///
    /// The path of a request in the account's files, with every `.` and `..` resolved as the server does it.
    ///
    private func path(of request: URLRequest) -> String {
        String((request.url?.standardized.path ?? "").dropFirst("/remote.php/dav/files/admin".count))
    }

    ///
    /// A mock which answers like a server holding the items at `paths`, of which folders end with a slash, and which confirms every change without carrying it out.
    ///
    private func makeSession(holding paths: [String]) -> MockRequesting {
        MockRequesting { request in
            switch request.httpMethod {
                case "PROPFIND":
                    let requested = path(of: request).split(separator: "/")
                    let listsContent = request.value(forHTTPHeaderField: "Depth") == "1"

                    let listed = paths.filter { path in
                        let components = path.split(separator: "/")
                        return components == requested || (listsContent && components.dropLast() == requested[...])
                    }

                    return listed.isEmpty ? (Data(), 404, nil) : (Data(multistatus(listed.map { multistatusItem("/remote.php/dav/files/admin\($0)") }).utf8), 207, nil)
                case "MKCOL", "PUT":
                    return (Data(), 201, nil)
                case "DELETE":
                    return (Data(), 204, nil)
                default:
                    return (Data("remote".utf8), 200, nil)
            }
        }
    }

    ///
    /// Write files with the given texts into a new folder in the temporary directory, which the test removes again.
    ///
    private func makeFolder(_ files: [String: String]) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FolderTransferRequestTests-\(UUID().uuidString)", isDirectory: true)

        for (path, text) in files {
            let file = folder.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }

        return folder
    }

    ///
    /// The relative paths of everything in a local folder.
    ///
    private func contents(of folder: URL) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: folder.path).sorted()
    }

    @Test("A forced download cancelled while it lists the server deletes nothing and ends its requests")
    func cancelledDownload() async throws {
        let folder = try makeFolder(["Album/1.jpg": "local", "Report.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        // The information about the folder and its own listing are answered, while the listing of the album stays in flight.
        let session = SuspendingRequesting(answering: 2, through: makeSession(holding: ["/Backup/", "/Backup/Album/", "/Backup/Album/1.jpg", "/Backup/Report.txt"]))
        let server = makeServer(session: session)

        let download = Task {
            try await server.download("/Backup", to: folder, force: true)
        }

        #expect(try await eventually { session.suspendedCount == 1 })
        download.cancel()

        await #expect(throws: CancellationError.self) {
            try await download.value
        }

        #expect(try contents(of: folder) == ["Album", "Album/1.jpg", "Report.txt"])
        #expect(try await eventually { session.suspendedCount == 0 })
    }

    @Test("A forced download replaces items renamed only in the case of their letters")
    func renamedCase() async throws {
        let folder = try makeFolder(["photos/1.jpg": "local", "report.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let session = makeSession(holding: ["/Backup/", "/Backup/Photos/", "/Backup/Photos/1.jpg", "/Backup/Report.txt"])
        try await makeServer(session: session).download("/Backup", to: folder, force: true)

        #expect(try contents(of: folder) == ["Photos", "Photos/1.jpg", "Report.txt"])
    }

    @Test("A forced download replaces a folder which became a file, and a file which became a folder")
    func changedKind() async throws {
        let folder = try makeFolder(["Notes/a.txt": "local", "Plan": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let session = makeSession(holding: ["/Backup/", "/Backup/Notes", "/Backup/Plan/", "/Backup/Plan/b.txt"])
        try await makeServer(session: session).download("/Backup", to: folder, force: true)

        #expect(try contents(of: folder) == ["Notes", "Plan", "Plan/b.txt"])
        #expect(try Data(contentsOf: folder.appendingPathComponent("Notes")) == Data("remote".utf8))
    }

    @Test("A forced download reports an item it cannot delete, but only after everything else has arrived")
    func lockedItem() async throws {
        let folder = try makeFolder(["Locked.txt": "local"])
        let locked = folder.appendingPathComponent("Locked.txt").path
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: locked)

        defer {
            try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: locked)
            try? FileManager.default.removeItem(at: folder)
        }

        let session = makeSession(holding: ["/Backup/", "/Backup/New.txt"])

        await #expect(throws: CocoaError.self) {
            try await makeServer(session: session).download("/Backup", to: folder, force: true)
        }

        #expect(try contents(of: folder) == ["Locked.txt", "New.txt"])
    }

    @Test("A forced upload deletes only what is missing locally, however the destination is written", arguments: ["/Backup/2026", "Backup/2026", "./Backup//2026/", "/Photos/../Backup/2026"])
    func destination(_ destination: String) async throws {
        let folder = try makeFolder(["New.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let session = makeSession(holding: ["/Backup/2026/", "/Backup/2026/Old.txt"])
        try await makeServer(session: session).upload(folder, to: destination, force: true)

        let changes = session.requests.filter { ["PUT", "DELETE"].contains($0.httpMethod) }
        #expect(changes.map { "\($0.httpMethod ?? "") \(path(of: $0))" } == ["PUT /Backup/2026/New.txt", "DELETE /Backup/2026/Old.txt"])
    }

    @Test("A forced upload replaces a folder which became a file, and a file which became a folder")
    func changedLocalKind() async throws {
        let folder = try makeFolder(["Notes": "local", "Plan/b.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let session = makeSession(holding: ["/Backup/", "/Backup/Notes/", "/Backup/Notes/a.txt", "/Backup/Plan"])
        try await makeServer(session: session).upload(folder, to: "/Backup", force: true)

        let changes = session.requests.filter { $0.httpMethod != "PROPFIND" }.map { "\($0.httpMethod ?? "") \(path(of: $0))" }
        #expect(changes.prefix(4) == ["MKCOL /Backup", "DELETE /Backup/Notes", "DELETE /Backup/Plan", "MKCOL /Backup/Plan"])
        #expect(changes.dropFirst(4).sorted() == ["DELETE /Backup/Notes/a.txt", "PUT /Backup/Notes", "PUT /Backup/Plan/b.txt"])
    }

    @Test("A symbolic link is uploaded under its own name as the file it leads to, and left out when it leads to no file")
    func symbolicLinks() async throws {
        let folder = try makeFolder(["Plan.txt": "inside"])
        let elsewhere = try makeFolder(["Plan.txt": "outside"])

        defer {
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: elsewhere)
        }

        let target = elsewhere.appendingPathComponent("Plan.txt")
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000_000)], ofItemAtPath: target.path)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("Link.txt"), withDestinationURL: target)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("Folder"), withDestinationURL: elsewhere)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("Missing.txt"), withDestinationURL: elsewhere.appendingPathComponent("Missing.txt"))

        let session = makeSession(holding: ["/Backup/"])
        try await makeServer(session: session).upload(folder, to: "/Backup", force: true)

        let uploads = session.requests.filter { $0.httpMethod == "PUT" }
        let texts = uploads.map { "\(path(of: $0)): \(String(decoding: $0.httpBody ?? Data(), as: UTF8.self))" }
        #expect(texts.sorted() == ["/Backup/Link.txt: outside", "/Backup/Plan.txt: inside"])
        #expect(uploads.first { path(of: $0) == "/Backup/Link.txt" }?.value(forHTTPHeaderField: "X-OC-Mtime") == "1000000000")
    }
}
