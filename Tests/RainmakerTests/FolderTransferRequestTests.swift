// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
import Rainmaker
import Testing

///
/// About what the transfer of a folder replaces, deletes and leaves alone where the recorded fixtures cannot tell, such as when it is cancelled, when names differ only in case, when an item changed its kind or cannot be deleted, when a name starts with a combining mark, and when the folder holds symbolic links.
///
/// The server is a ``MemoryWebDAV``, so that the tests can check what is left on it. ``FileTransferRequestTests`` does the same for single files.
///
@Suite("Folder Transfer Requests") struct FolderTransferRequestTests: TransferTesting {
    ///
    /// The relative paths of files whose own or whose folder's name starts with a character Swift takes for one together with the slash before it: a combining accent, the selector and the joiner of emojis, and a vowel sign.
    ///
    static let namesWithMarks = ["\u{301}", "\u{FE0F}", "\u{200D}", "\u{93E}"].flatMap { ["\($0)a.txt", "Sub/\($0)b.txt", "\($0)Sub/c.txt"] }

    ///
    /// Whether the volume of the temporary directory takes names for the same which only differ in case, as that of a Mac usually does and that of an iPhone does not.
    ///
    static let ignoresCase = (try? FileManager.default.temporaryDirectory.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]).volumeSupportsCaseSensitiveNames) != true

    // MARK: - Downloads

    @Test("A forced download cancelled while it lists the server deletes nothing and ends its requests")
    func cancelledDownload() async throws {
        let folder = try makeFolder(["Album/1.jpg": "local", "Report.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        // The information about the folder and its own listing are answered, while the listing of the album stays in flight.
        let session = SuspendingRequesting(answering: 2, through: MockRequesting(responder: MemoryWebDAV(["/Backup/Album/1.jpg", "/Backup/Report.txt"]).answer))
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

        let session = MockRequesting(responder: MemoryWebDAV(["/Backup/Photos/1.jpg", "/Backup/Report.txt"]).answer)
        try await makeServer(session: session).download("/Backup", to: folder, force: true)

        #expect(try contents(of: folder) == ["Photos", "Photos/1.jpg", "Report.txt"])
    }

    @Test("A forced download replaces a folder which became a file, and a file which became a folder")
    func changedKind() async throws {
        let folder = try makeFolder(["Notes/a.txt": "local", "Plan": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let session = MockRequesting(responder: MemoryWebDAV(["/Backup/Notes", "/Backup/Plan/b.txt"]).answer)
        try await makeServer(session: session).download("/Backup", to: folder, force: true)

        #expect(try contents(of: folder) == ["Notes", "Plan", "Plan/b.txt"])
        #expect(try text(of: folder.appendingPathComponent("Notes")) == "remote")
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

        let session = MockRequesting(responder: MemoryWebDAV(["/Backup/New.txt"]).answer)

        await #expect(throws: CocoaError.self) {
            try await makeServer(session: session).download("/Backup", to: folder, force: true)
        }

        #expect(try contents(of: folder) == ["Locked.txt", "New.txt"])
    }

    @Test("A forced download lets everything else arrive when a locked item is in the way of one of another kind", arguments: [["/Backup/Plan", "/Backup/Zoo.txt"], ["/Backup/Plan/New/b.txt", "/Backup/Zoo.txt"]])
    func lockedItemOfAnotherKind(paths: [String]) async throws {
        let isFolder = paths.contains("/Backup/Plan")
        let folder = try makeFolder([isFolder ? "Plan/a.txt" : "Plan": "local"])
        let locked = folder.appendingPathComponent("Plan").path
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: locked)

        defer {
            try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: locked)
            try? FileManager.default.removeItem(at: folder)
        }

        await #expect(throws: CocoaError.self) {
            try await makeServer(session: MockRequesting(responder: MemoryWebDAV(paths).answer)).download("/Backup", to: folder, force: true)
        }

        #expect(try contents(of: folder) == (isFolder ? ["Plan", "Plan/a.txt", "Zoo.txt"] : ["Plan", "Zoo.txt"]))
    }

    @Test("A download into a folder which is not empty changes nothing without force")
    func directoryNotEmptyLocally() async throws {
        let folder = try makeFolder(["Mine.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let session = MockRequesting(responder: MemoryWebDAV(["/Backup/Theirs.txt"]).answer)

        await #expect(throws: RainmakerError.directoryNotEmpty) {
            try await makeServer(session: session).download("/Backup", to: folder)
        }

        #expect(try contents(of: folder) == ["Mine.txt"])
        #expect(session.requests.contains { $0.httpMethod == "GET" } == false)
    }

    @Test("A download refuses names the local volume takes for the same one before it changes anything", arguments: [["Photo.jpg", "photo.jpg"], ["Photos/1.jpg", "photos/2.jpg"], ["Album", "album/1.jpg"], ["Straße.txt", "Strasse.txt"], ["Caf\u{E9}.txt", "Cafe\u{301}.txt"]])
    func namesOfTheSamePlace(names: [String]) async throws {
        let folder = try makeFolder(["Old.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let session = MockRequesting(responder: MemoryWebDAV(names.map { "/Backup/\($0)" }).answer)
        let server = makeServer(session: session)

        // The two composed differently are equal in Swift as well, and every volume ignores the difference.
        guard Self.ignoresCase || names[0] == names[1] else {
            try await server.download("/Backup", to: folder, force: true)
            #expect(try Set(contents(of: folder)).isSuperset(of: names))
            return
        }

        await #expect {
            try await server.download("/Backup", to: folder, force: true)
        } throws: { error in
            guard case RainmakerError.fileAlreadyExists = error else {
                return false
            }

            return true
        }

        #expect(try contents(of: folder) == ["Old.txt"])
        #expect(session.requests.contains { $0.httpMethod == "GET" } == false)
    }

    @Test("A download puts names which start with a combining mark into their folders")
    func marksInDownloads() async throws {
        let folder = try makeFolder()

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let server = MemoryWebDAV(Self.namesWithMarks.map { "/Backup/\($0)" })
        try await makeServer(session: MockRequesting(responder: server.answer)).download("/Backup", to: folder)

        for name in Self.namesWithMarks {
            #expect(try text(of: folder.appendingPathComponent(name)) == "remote")
        }

        // The second download finds every file again, so none has to be sent once more.
        let session = MockRequesting(responder: server.answer)
        try await makeServer(session: session).download("/Backup", to: folder, force: true)
        #expect(session.requests.contains { $0.httpMethod == "GET" } == false)
    }

    @Test("A forced download follows symbolic links, and replaces those which lead to nothing")
    func linksInDownloads() async throws {
        let elsewhere = try makeFolder(["Plan.txt": "outside", "Album/1.jpg": "outside", "Album/Private.txt": "outside"])
        let folder = try makeFolder()

        defer {
            try? FileManager.default.removeItem(at: elsewhere)
            try? FileManager.default.removeItem(at: folder)
        }

        // The targets are older than the files on the server, while the links are as new as this test.
        for name in ["Plan.txt", "Album/1.jpg"] {
            try setModification(of: elsewhere.appendingPathComponent(name), to: 1_000_000_000)
        }

        for name in ["Plan.txt", "Album", "Missing.txt", "Missing"] {
            try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent(name), withDestinationURL: elsewhere.appendingPathComponent(name))
        }

        let session = MockRequesting(responder: MemoryWebDAV(["/Backup/Plan.txt", "/Backup/Album/1.jpg", "/Backup/Missing.txt", "/Backup/Missing/2.jpg"]).answer)
        try await makeServer(session: session).download("/Backup", to: folder, force: true)

        #expect(try contents(of: folder) == ["Album", "Missing", "Missing.txt", "Missing/2.jpg", "Plan.txt"])
        #expect(try contents(of: elsewhere) == ["Album", "Album/1.jpg", "Album/Private.txt", "Plan.txt"])

        for file in [elsewhere.appendingPathComponent("Plan.txt"), elsewhere.appendingPathComponent("Album/1.jpg"), folder.appendingPathComponent("Missing.txt")] {
            #expect(try text(of: file) == "remote")
        }

        for name in ["Plan.txt", "Album"] {
            #expect(throws: Never.self) {
                try FileManager.default.destinationOfSymbolicLink(atPath: folder.appendingPathComponent(name).path)
            }
        }
    }

    @Test("A forced download deletes nothing behind a symbolic link to a folder, and lets everything else arrive when an item of another kind is in the way there", arguments: [("/Backup/Album/Plan", "Plan/Thesis.txt"), ("/Backup/Album/Plan/", "Plan"), ("/Backup/Album/Plan/New.txt", "Plan"), ("/Backup/Album/Plan/New.txt", nil)] as [(String, String?)])
    func itemOfAnotherKindBehindLink(path: String, item: String?) async throws {
        let elsewhere = try makeFolder(item.map { [$0: "outside"] } ?? [:])
        let folder = try makeFolder()
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("Album"), withDestinationURL: elsewhere)

        defer {
            try? FileManager.default.removeItem(at: elsewhere)
            try? FileManager.default.removeItem(at: folder)
        }

        // Without an item, a link which leads to nothing is in the way.
        if item == nil {
            try FileManager.default.createSymbolicLink(at: elsewhere.appendingPathComponent("Plan"), withDestinationURL: elsewhere.appendingPathComponent("Missing"))
        }

        let existing = try contents(of: elsewhere)

        // Everything on the server is newer than what is in the way.
        let remote = MemoryWebDAV([])
        remote.write(path.hasSuffix("/") ? nil : "remote", to: path, modification: Date().addingTimeInterval(3600))
        remote.write("remote", to: "/Backup/Album/1.jpg")
        remote.write("remote", to: "/Backup/Zoo.txt")

        await #expect(throws: RainmakerError.fileAlreadyExists(folder.appendingPathComponent("Album/Plan", isDirectory: false))) {
            try await makeServer(session: MockRequesting(responder: remote.answer)).download("/Backup", to: folder, force: true)
        }

        #expect(try contents(of: elsewhere) == ["1.jpg"] + existing)
        #expect(try contents(of: folder) == ["Album", "Zoo.txt"])

        if let item {
            #expect(try text(of: elsewhere.appendingPathComponent(item)) == "outside")
        }
    }

    // MARK: - Uploads

    @Test("A forced upload deletes only what is missing locally, however the destination is written", arguments: ["/Backup/2026", "Backup/2026", "./Backup//2026/", "/Photos/../Backup/2026"])
    func destination(_ destination: String) async throws {
        let folder = try makeFolder(["New.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let session = MockRequesting(responder: MemoryWebDAV(["/Backup/2026/Old.txt"]).answer)
        try await makeServer(session: session).upload(folder, to: destination, force: true)

        // The first request creates the destination as it is written.
        #expect(changes(in: session).dropFirst() == ["PUT /Backup/2026/New.txt", "DELETE /Backup/2026/Old.txt"])
    }

    @Test("A forced upload replaces a folder which became a file, and a file which became a folder")
    func changedLocalKind() async throws {
        let folder = try makeFolder(["Notes": "local", "Plan/b.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        // What is in the way on the server is newer than the local items.
        let backup = MemoryWebDAV([])

        for path in ["/Backup/Notes/a.txt", "/Backup/Plan"] {
            backup.write("remote", to: path, modification: Date().addingTimeInterval(3600))
        }

        try await makeServer(session: MockRequesting(responder: backup.answer)).upload(folder, to: "/Backup", force: true)

        #expect(backup.paths == ["/Backup/", "/Backup/Notes", "/Backup/Plan/", "/Backup/Plan/b.txt"])
        #expect(backup.text(at: "/Backup/Notes") == "local")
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

        let backup = MemoryWebDAV(["/Backup/"])
        let session = MockRequesting(responder: backup.answer)
        try await makeServer(session: session).upload(folder, to: "/Backup", force: true)

        #expect(backup.paths == ["/Backup/", "/Backup/Link.txt", "/Backup/Plan.txt"])
        #expect(backup.text(at: "/Backup/Link.txt") == "outside")
        #expect(backup.text(at: "/Backup/Plan.txt") == "inside")
        #expect(session.requests.first { $0.httpMethod == "PUT" && $0.url?.lastPathComponent == "Link.txt" }?.value(forHTTPHeaderField: "X-OC-Mtime") == "1000000000")
    }

    @Test("A forced upload keeps what the server holds in the place of a symbolic link it leaves out")
    func linksLeftOutOfUploads() async throws {
        let elsewhere = try makeFolder()
        let folder = try makeFolder()

        defer {
            try? FileManager.default.removeItem(at: elsewhere)
            try? FileManager.default.removeItem(at: folder)
        }

        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("Album"), withDestinationURL: elsewhere)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("Missing"), withDestinationURL: elsewhere.appendingPathComponent("Missing"))

        // The last two are the only ones without a local counterpart, although the first of them starts like the name of a link.
        let kept = ["/Backup/Album/1.jpg", "/Backup/Album/\u{301}2.jpg", "/Backup/Album/Sub/3.jpg", "/Backup/Missing/4.jpg"]
        let backup = MemoryWebDAV(kept + ["/Backup/Album 2/5.jpg", "/Backup/Old.txt"])
        try await makeServer(session: MockRequesting(responder: backup.answer)).upload(folder, to: "/Backup", force: true)

        #expect(backup.paths == MemoryWebDAV(kept).paths)
    }

    @Test("A folder is transferred through a symbolic link to it")
    func linkToTheFolder() async throws {
        let elsewhere = try makeFolder(["Plan.txt": "local", "Sub/a.txt": "local"])
        let folder = try makeFolder()
        let link = folder.appendingPathComponent("Link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: elsewhere)

        defer {
            try? FileManager.default.removeItem(at: elsewhere)
            try? FileManager.default.removeItem(at: folder)
        }

        let backup = MemoryWebDAV(["/Backup/Old.txt", "/New/b.txt"])
        let server = makeServer(session: MockRequesting(responder: backup.answer))
        try await server.upload(link, to: "/Backup", force: true)
        #expect(backup.paths == ["/Backup/", "/Backup/Plan.txt", "/Backup/Sub/", "/Backup/Sub/a.txt", "/New/", "/New/b.txt"])

        try await server.download("/New", to: link, force: true)
        #expect(try contents(of: elsewhere) == ["b.txt"])
    }

    @Test("A forced upload finds the counterparts of names which start with a combining mark", arguments: ["/", "/Backup"])
    func marksInUploads(destination: String) async throws {
        let folder = try makeFolder(Dictionary(uniqueKeysWithValues: Self.namesWithMarks.map { ($0, "local") }))

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let root = destination == "/" ? "" : destination
        let backup = MemoryWebDAV(Self.namesWithMarks.map { "\(root)/\($0)" })
        let paths = backup.paths
        let session = MockRequesting(responder: backup.answer)
        try await makeServer(session: session).upload(folder, to: destination, force: true)

        #expect(backup.paths == paths)
        #expect(changes(in: session).contains { $0.hasPrefix("DELETE") } == false)

        for name in Self.namesWithMarks {
            #expect(backup.text(at: "\(root)/\(name)") == "local")
        }
    }

    @Test("A forced upload sends only the files which changed")
    func unchangedFiles() async throws {
        let folder = try makeFolder(["Same.txt": "local", "Sub/Same.txt": "local", "Changed.txt": "local", "Newer.txt": "local"])
        let names = try contents(of: folder).filter { $0.hasSuffix(".txt") }

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        // The server keeps no fractions of a second.
        for name in names {
            try setModification(of: folder.appendingPathComponent(name), to: 1_600_000_000.25)
        }

        let backup = MemoryWebDAV([])
        try await makeServer(session: MockRequesting(responder: backup.answer)).upload(folder, to: "/Backup")
        #expect(names.allSatisfy { backup.text(at: "/Backup/\($0)") == "local" })

        // One file changes within the same second, and somebody else changes another one on the server later.
        try Data("local again".utf8).write(to: folder.appendingPathComponent("Changed.txt"))
        try setModification(of: folder.appendingPathComponent("Changed.txt"), to: 1_600_000_000.75)
        backup.write("theirs", to: "/Backup/Newer.txt", modification: Date(timeIntervalSince1970: 1_600_000_001))

        let session = MockRequesting(responder: backup.answer)
        try await makeServer(session: session).upload(folder, to: "/Backup", force: true)

        #expect(changes(in: session) == ["MKCOL /Backup", "PUT /Backup/Changed.txt"])
        #expect(backup.text(at: "/Backup/Changed.txt") == "local again")
        #expect(backup.text(at: "/Backup/Newer.txt") == "theirs")

        // Beyond the listing of the two folders, only the changed file is looked up.
        #expect(session.requests.filter { $0.httpMethod == "PROPFIND" && $0.value(forHTTPHeaderField: "Depth") == "0" }.map { $0.url?.lastPathComponent } == ["Changed.txt"])
    }

    @Test("An upload into a folder which is not empty changes nothing without force")
    func directoryNotEmptyOnTheServer() async throws {
        let folder = try makeFolder(["Mine.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let backup = MemoryWebDAV(["/Backup/Theirs.txt"])

        await #expect(throws: RainmakerError.directoryNotEmpty) {
            try await makeServer(session: MockRequesting(responder: backup.answer)).upload(folder, to: "/Backup")
        }

        #expect(backup.paths == ["/Backup/", "/Backup/Theirs.txt"])
    }

    @Test("A forced upload changes nothing when it cannot read all of the local folder")
    func unreadableFolder() async throws {
        let folder = try makeFolder(["Secret/a.txt": "local", "b.txt": "local"])
        let secret = folder.appendingPathComponent("Secret").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: secret)

        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: secret)
            try? FileManager.default.removeItem(at: folder)
        }

        let backup = MemoryWebDAV(["/Backup/Secret/a.txt", "/Backup/Secret/Old.txt"])

        await #expect {
            try await makeServer(session: MockRequesting(responder: backup.answer)).upload(folder, to: "/Backup", force: true)
        } throws: { error in
            guard case RainmakerError.enumeration = error else {
                return false
            }

            return true
        }

        #expect(backup.paths == ["/Backup/", "/Backup/Secret/", "/Backup/Secret/Old.txt", "/Backup/Secret/a.txt"])
    }
}
