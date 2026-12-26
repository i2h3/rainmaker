// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
import Rainmaker
import Testing

///
/// About what the transfer of a single file replaces and leaves alone where the recorded fixtures cannot tell: a folder with the name of the file, a symbolic link, a file somebody else uploads meanwhile, and a file which did not change.
///
/// The server is a ``MemoryWebDAV``, so that the tests can check what is left on it. ``FolderTransferRequestTests`` does the same for folders.
///
@Suite("File Transfer Requests") struct FileTransferRequestTests: TransferTesting {
    // MARK: - Downloads

    @Test("A download never replaces a folder with the name of the file", arguments: [false, true])
    func folderInTheWayOfDownload(force: Bool) async throws {
        let folder = try makeFolder(["Report.pdf/Thesis.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        // The file on the server is newer than the folder.
        let remote = MemoryWebDAV([])
        remote.write("remote", to: "/Report.pdf", modification: Date().addingTimeInterval(3600))

        let session = MockRequesting(responder: remote.answer)

        await #expect(throws: RainmakerError.fileAlreadyExists(folder.appendingPathComponent("Report.pdf", isDirectory: false))) {
            try await makeServer(session: session).download("/Report.pdf", to: folder, force: force)
        }

        #expect(try contents(of: folder) == ["Report.pdf", "Report.pdf/Thesis.txt"])
        #expect(session.requests.contains { $0.httpMethod == "GET" } == false)
    }

    @Test("A folder which appears during a forced download of the file is not replaced either")
    func folderAppearingDuringDownload() async throws {
        let folder = try makeFolder()

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let remote = MemoryWebDAV(["/Report.pdf"])

        remote.willAnswer = { request in
            if request.httpMethod == "GET" {
                try? FileManager.default.createDirectory(at: folder.appendingPathComponent("Report.pdf/Chapters"), withIntermediateDirectories: true)
            }
        }

        await #expect(throws: RainmakerError.fileAlreadyExists(folder.appendingPathComponent("Report.pdf", isDirectory: false))) {
            try await makeServer(session: MockRequesting(responder: remote.answer)).download("/Report.pdf", to: folder, force: true)
        }

        #expect(try contents(of: folder) == ["Report.pdf", "Report.pdf/Chapters"])
    }

    @Test("A downloaded file is named like in its path, whatever name the server displays")
    func displayedName() async throws {
        let folder = try makeFolder(["Inside/Old.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let listing = multistatus([multistatusItem("/remote.php/dav/files/admin/Shared/Report.txt", displayName: "../Escaped.txt")])
        let session = MockRequesting { $0.httpMethod == "PROPFIND" ? (Data(listing.utf8), 207, nil) : (Data("remote".utf8), 200, nil) }
        try await makeServer(session: session).download("/Shared/Report.txt", to: folder.appendingPathComponent("Inside"))

        #expect(try contents(of: folder) == ["Inside", "Inside/Old.txt", "Inside/Report.txt"])
    }

    @Test("A forced download replaces the file a symbolic link leads to rather than the link")
    func linkInTheWay() async throws {
        let folder = try makeFolder(["Elsewhere/Plan.txt": "local", "Inside/Old.txt": "local"])
        let target = folder.appendingPathComponent("Elsewhere/Plan.txt")
        let link = folder.appendingPathComponent("Inside/Plan.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        // The file is older than the one on the server, while the link is as new as this test.
        try setModification(of: target, to: 1_000_000_000)

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        try await makeServer(session: MockRequesting(responder: MemoryWebDAV(["/Plan.txt"]).answer)).download("/Plan.txt", to: folder.appendingPathComponent("Inside"), force: true)

        #expect(try text(of: target) == "remote")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == target.path)
    }

    @Test("A symbolic link which leads to nothing is only replaced with force", arguments: [false, true])
    func brokenLinkInTheWay(force: Bool) async throws {
        let folder = try makeFolder()
        let link = folder.appendingPathComponent("Plan.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder.appendingPathComponent("Missing.txt"))

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let session = MockRequesting(responder: MemoryWebDAV(["/Plan.txt"]).answer)
        let server = makeServer(session: session)

        if force {
            try await server.download("/Plan.txt", to: folder, force: true)
            #expect(try contents(of: folder) == ["Plan.txt"])
            #expect(try text(of: link) == "remote")
        } else {
            await #expect(throws: RainmakerError.fileAlreadyExists(link)) {
                try await server.download("/Plan.txt", to: folder)
            }

            #expect(session.requests.contains { $0.httpMethod == "GET" } == false)
        }
    }

    @Test("A forced download replaces a file only when it changed, even within the same second", arguments: [("local", 1_600_000_000.75, false), ("local again", 1_600_000_000.75, true), ("local", 1_599_999_999.75, true), ("local again", 1_600_000_001, false)])
    func unchangedLocalFile(text: String, localModification: TimeInterval, isReplaced: Bool) async throws {
        let folder = try makeFolder(["Plan.txt": text])
        let file = folder.appendingPathComponent("Plan.txt")
        try setModification(of: file, to: localModification)

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        // The text on the server is as long as the shorter local one.
        let remote = MemoryWebDAV([])
        remote.write("cloud", to: "/Plan.txt", modification: Date(timeIntervalSince1970: 1_600_000_000))

        let session = MockRequesting(responder: remote.answer)
        try await makeServer(session: session).download("/Plan.txt", to: folder, force: true)

        #expect(session.requests.contains { $0.httpMethod == "GET" } == isReplaced)
        #expect(try self.text(of: file) == (isReplaced ? "cloud" : text))
    }

    // MARK: - Uploads

    @Test("An upload never replaces a folder with the name of the file", arguments: [false, true])
    func folderInTheWayOfUpload(force: Bool) async throws {
        let folder = try makeFolder(["Report.pdf": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let remote = MemoryWebDAV(["/Backup/Report.pdf/Thesis.txt"])
        let server = makeServer(session: MockRequesting(responder: remote.answer))

        await #expect(throws: RainmakerError.fileAlreadyExists(server.webDAVAddress.appendingPathComponent("Backup/Report.pdf"))) {
            try await server.upload(folder.appendingPathComponent("Report.pdf"), to: "/Backup", force: force)
        }

        #expect(remote.paths == ["/Backup/", "/Backup/Report.pdf/", "/Backup/Report.pdf/Thesis.txt"])
    }

    @Test("A file somebody else uploads after the check is only replaced with force", arguments: [false, true])
    func interveningFile(force: Bool) async throws {
        let folder = try makeFolder(["Plan.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let remote = MemoryWebDAV(["/Backup/"])

        remote.willAnswer = { [unowned remote] request in
            if request.httpMethod == "PUT" {
                remote.write("theirs", to: "/Backup/Plan.txt")
            }
        }

        let server = makeServer(session: MockRequesting(responder: remote.answer))

        if force {
            try await server.upload(folder.appendingPathComponent("Plan.txt"), to: "/Backup", force: true)
        } else {
            await #expect(throws: RainmakerError.fileAlreadyExists(server.webDAVAddress.appendingPathComponent("Backup/Plan.txt"))) {
                try await server.upload(folder.appendingPathComponent("Plan.txt"), to: "/Backup")
            }
        }

        #expect(remote.text(at: "/Backup/Plan.txt") == (force ? "local" : "theirs"))
    }

    @Test("A forced upload sends a file only when it changed, even within the same second", arguments: [("local", 1_600_000_000, false), ("local again", 1_600_000_000, true), ("local", 1_599_999_999, true), ("local again", 1_600_000_001, false)])
    func unchangedFile(text: String, remoteModification: TimeInterval, isSent: Bool) async throws {
        let folder = try makeFolder(["Plan.txt": text])
        let file = folder.appendingPathComponent("Plan.txt")
        try setModification(of: file, to: 1_600_000_000.75)

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        // The text on the server is as long as the shorter local one.
        let remote = MemoryWebDAV([])
        remote.write("cloud", to: "/Plan.txt", modification: Date(timeIntervalSince1970: remoteModification))

        let session = MockRequesting(responder: remote.answer)
        try await makeServer(session: session).upload(file, to: "/", force: true)

        #expect(changes(in: session) == (isSent ? ["PUT /Plan.txt"] : []))
    }
}
