// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
import Rainmaker
import Testing

///
/// About what the transfer of a single file replaces and leaves alone where the recorded fixtures cannot tell: a folder with the name of the file, a symbolic link, a file which appears on either side meanwhile, a file which did not change, and a server which answers with an error.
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

    @Test("A download without force never replaces a file, also not one which appears meanwhile", arguments: [false, true])
    func fileInTheWayOfDownload(appearsMeanwhile: Bool) async throws {
        let folder = try makeFolder(appearsMeanwhile ? [:] : ["Plan.txt": "local"])
        let file = folder.appendingPathComponent("Plan.txt")

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        // The file on the server is newer, so that nothing but the missing force protects the local one.
        let remote = MemoryWebDAV([])
        remote.write("remote", to: "/Plan.txt", modification: Date().addingTimeInterval(3600))

        remote.willAnswer = { request in
            if appearsMeanwhile, request.httpMethod == "GET" {
                try? Data("local".utf8).write(to: file)
            }
        }

        await #expect(throws: RainmakerError.fileAlreadyExists(file)) {
            try await makeServer(session: MockRequesting(responder: remote.answer)).download("/Plan.txt", to: folder)
        }

        #expect(try text(of: file) == "local")
    }

    @Test("A forced download keeps a newer file which is saved only while it runs", arguments: [false, true])
    func fileSavedDuringForcedDownload(existedBefore: Bool) async throws {
        let folder = try makeFolder(existedBefore ? ["Plan.txt": "local"] : [:])
        let file = folder.appendingPathComponent("Plan.txt")

        if existedBefore {
            try setModification(of: file, to: 1_000_000_000)
        }

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let remote = MemoryWebDAV(["/Plan.txt"])

        remote.willAnswer = { request in
            if request.httpMethod == "GET" {
                try? Data("saved meanwhile".utf8).write(to: file)
            }
        }

        try await makeServer(session: MockRequesting(responder: remote.answer)).download("/Plan.txt", to: folder, force: true)

        // Without its own date, the file would pass for the version on the server from then on.
        #expect(try text(of: file) == "saved meanwhile")
        #expect(try modification(of: file) > MemoryWebDAV.modification)
    }

    @Test("A download goes to the parent of the folder a symbolic link leads to when .. follows the link", arguments: [false, true])
    func parentOfLinkedFolder(force: Bool) async throws {
        let folder = try makeFolder(["Elsewhere/Output/Old.txt": "local", "Output/Plan.txt": "local"])
        let neighbor = folder.appendingPathComponent("Output/Plan.txt")
        try setModification(of: neighbor, to: 1_000_000_000)

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        try await makeServer(session: MockRequesting(responder: MemoryWebDAV(["/Plan.txt"]).answer)).download("/Plan.txt", to: makePathThroughLink(in: folder), force: force)

        #expect(try text(of: folder.appendingPathComponent("Elsewhere/Output/Plan.txt")) == "remote")
        #expect(try text(of: neighbor) == "local")
    }

    @Test("The page of an error never becomes the content of a file", arguments: [(404, RainmakerError.notFound), (500, .unexpectedStatus(code: 500)), (503, .unexpectedStatus(code: 503))])
    func errorPage(statusCode: Int, error: RainmakerError) async throws {
        let folder = try makeFolder(["Plan.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        // The file on the server is newer, but the server fails to send it.
        let remote = MemoryWebDAV([])
        remote.write("remote", to: "/Plan.txt", modification: Date().addingTimeInterval(3600))

        let session = MockRequesting { $0.httpMethod == "GET" ? (Data("<html>Maintenance</html>".utf8), statusCode, nil) : remote.answer(to: $0) }

        await #expect(throws: error) {
            try await makeServer(session: session).download("/Plan.txt", to: folder, force: true)
        }

        #expect(try text(of: folder.appendingPathComponent("Plan.txt")) == "local")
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

    @Test("A forced download replaces a file with an empty one only when that is newer, because some servers deliver a large file empty", arguments: [(1_600_000_000, false), (1_600_000_001, true)])
    func emptyRemoteFile(remoteModification: TimeInterval, isReplaced: Bool) async throws {
        let folder = try makeFolder(["Film.mov": "local"])
        let file = folder.appendingPathComponent("Film.mov")
        try setModification(of: file, to: 1_600_000_000.75)

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let remote = MemoryWebDAV([])
        remote.write("", to: "/Film.mov", modification: Date(timeIntervalSince1970: remoteModification))

        try await makeServer(session: MockRequesting(responder: remote.answer)).download("/Film.mov", to: folder, force: true)

        #expect(try text(of: file) == (isReplaced ? "" : "local"))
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

    @Test("A file cannot be uploaded into a folder which does not exist or is a file", arguments: [404, 409])
    func missingFolder(status: Int) async throws {
        let folder = try makeFolder(["Plan.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let server = makeServer(session: MockRequesting { (Data(), $0.httpMethod == "PUT" ? status : 404, nil) })

        await #expect(throws: RainmakerError.notFound) {
            try await server.upload(folder.appendingPathComponent("Plan.txt"), to: "/Missing")
        }
    }

    @Test("An upload never undoes what somebody else does on the server after the lookup, not even with force", arguments: [(nil, "theirs", false), (nil, "theirs", true), ("older", "theirs", true), ("older", nil, true)] as [(String?, String?, Bool)])
    func interveningChange(textAtLookup: String?, textAtUpload: String?, force: Bool) async throws {
        let folder = try makeFolder(["Plan.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let remote = MemoryWebDAV(["/Backup/"])

        if let textAtLookup {
            remote.write(textAtLookup, to: "/Backup/Plan.txt")
        }

        remote.willAnswer = { [unowned remote] request in
            guard request.httpMethod == "PUT" else {
                return
            }

            remote.remove("/Backup/Plan.txt")

            if let textAtUpload {
                remote.write(textAtUpload, to: "/Backup/Plan.txt", modification: Date().addingTimeInterval(60))
            }
        }

        let server = makeServer(session: MockRequesting(responder: remote.answer))
        let address = server.webDAVAddress.appendingPathComponent("Backup/Plan.txt")

        await #expect(throws: force ? RainmakerError.destinationChanged(address) : .fileAlreadyExists(address)) {
            try await server.upload(folder.appendingPathComponent("Plan.txt"), to: "/Backup", force: force)
        }

        #expect(remote.text(at: "/Backup/Plan.txt") == textAtUpload)
    }

    @Test("A refused upload still reports the change when it cannot look up what the server holds")
    func failedLookupAfterRefusal() async throws {
        let folder = try makeFolder(["Plan.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let lookups = LockedValue(0)
        let session = MockRequesting { request in
            guard request.httpMethod == "PROPFIND" else {
                return (Data(), 412, nil)
            }

            return (Data(), lookups.withValue { $0 += 1; return $0 } == 1 ? 404 : 503, nil)
        }

        let server = makeServer(session: session)

        await #expect(throws: RainmakerError.destinationChanged(server.webDAVAddress.appendingPathComponent("Plan.txt"))) {
            try await server.upload(folder.appendingPathComponent("Plan.txt"), to: "/", force: true)
        }
    }

    @Test("A refused upload which is cancelled while it looks up what the server holds reports no change")
    func cancelledLookupAfterRefusal() async throws {
        let folder = try makeFolder(["Plan.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let lookups = LockedValue(0)
        let answering = MockRequesting { (Data(), $0.httpMethod == "PROPFIND" ? 404 : 412, nil) }
        let session = SuspendingRequesting(suspending: { $0.httpMethod == "PROPFIND" && lookups.withValue { $0 += 1; return $0 } == 2 }, through: answering)
        let server = makeServer(session: session)

        let upload = Task {
            try await server.upload(folder.appendingPathComponent("Plan.txt"), to: "/", force: true)
        }

        #expect(try await eventually { session.suspendedCount == 1 })
        upload.cancel()

        let result = await upload.result

        #expect(throws: CancellationError.self) {
            try result.get()
        }
    }

    @Test("A forced upload does not mind when the same version arrives after the lookup", arguments: [false, true])
    func interveningSameVersion(exists: Bool) async throws {
        let folder = try makeFolder(["Plan.txt": "local"])
        let file = folder.appendingPathComponent("Plan.txt")
        try setModification(of: file, to: 1_600_000_000.75)

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        // This is what the server sees of a proxy which sends the request once more.
        let remote = MemoryWebDAV(exists ? ["/Plan.txt"] : [])

        remote.willAnswer = { [unowned remote] request in
            if request.httpMethod == "PUT" {
                remote.write("local", to: "/Plan.txt", modification: Date(timeIntervalSince1970: 1_600_000_000))
            }
        }

        let session = MockRequesting(responder: remote.answer)
        try await makeServer(session: session).upload(file, to: "/", force: true)

        #expect(session.requests.map(\.httpMethod) == ["PROPFIND", "PUT", "PROPFIND"])
    }

    @Test("A forced upload replaces nothing when it cannot look up what the server holds")
    func failingLookup() async throws {
        let folder = try makeFolder(["Plan.txt": "local"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        // The file on the server is newer, but the server fails to tell.
        let remote = MemoryWebDAV([])
        remote.write("theirs", to: "/Plan.txt", modification: Date().addingTimeInterval(3600))

        let session = MockRequesting { $0.httpMethod == "PROPFIND" ? (Data(), 503, nil) : remote.answer(to: $0) }

        await #expect(throws: RainmakerError.unexpectedStatus(code: 503)) {
            try await makeServer(session: session).upload(folder.appendingPathComponent("Plan.txt"), to: "/", force: true)
        }

        #expect(remote.text(at: "/Plan.txt") == "theirs")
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

        // A file which is not sent need not be readable.
        try FileManager.default.setAttributes([.posixPermissions: isSent ? 0o600 : 0], ofItemAtPath: file.path)

        let session = MockRequesting(responder: remote.answer)
        try await makeServer(session: session).upload(file, to: "/", force: true)

        #expect(changes(in: session) == (isSent ? ["PUT /Plan.txt"] : []))
    }

    @Test("A forced upload of a file which cannot be read, or not any more after the lookup, changes nothing, whether it fits into one request or not", arguments: [5, Server.minimumChunkSize + 1], [false, true])
    func unreadableFile(size: Int, disappears: Bool) async throws {
        let folder = try makeFolder(["Draft.txt": String(repeating: "a", count: size)])
        let file = folder.appendingPathComponent("Draft.txt")
        let link = folder.appendingPathComponent("Plan.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        try FileManager.default.setAttributes([.posixPermissions: disappears ? 0o600 : 0], ofItemAtPath: file.path)

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let remote = MemoryWebDAV(["/Plan.txt"])

        remote.willAnswer = { _ in
            if disappears {
                try? FileManager.default.removeItem(at: file)
            }
        }

        let session = MockRequesting(responder: remote.answer)

        let error = await #expect(throws: CocoaError.self) {
            try await makeServer(session: session).upload(link, to: "/", force: true, chunkSize: Server.minimumChunkSize)
        }

        // The error names the file as the caller does, not the one the link leads to.
        #expect(error?.code == .fileReadUnknown)
        #expect(error?.filePath == link.path)
        #expect(changes(in: session).isEmpty)
    }

    @Test("An upload refuses a device and names it as the caller does", arguments: ["/dev/null", "Link"])
    func device(path: String) async throws {
        let folder = try makeFolder()
        try FileManager.default.createSymbolicLink(atPath: folder.path + "/Link", withDestinationPath: "/dev/null")

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let source = path == "Link" ? folder.appendingPathComponent(path) : URL(fileURLWithPath: path)
        let session = MockRequesting(responder: MemoryWebDAV(["/null", "/Link"]).answer)

        let error = await #expect(throws: CocoaError.self) {
            try await makeServer(session: session).upload(source, to: "/", force: true)
        }

        #expect(error?.code == .fileReadUnknown)
        #expect(error?.filePath == source.path)
        #expect(session.requests.isEmpty)
    }

    @Test("An upload refuses a pipe at once, rather than waiting for its content or sending none")
    func pipe() async throws {
        let folder = try makeFolder()
        let pipe = folder.appendingPathComponent("Pipe")
        try #require(mkfifo(pipe.path, 0o600) == 0)

        defer {
            // Opening a pipe waits until somebody opens it for writing, which ends an upload which does so nevertheless.
            close(open(pipe.path, O_RDWR | O_NONBLOCK))
            try? FileManager.default.removeItem(at: folder)
        }

        let session = MockRequesting(responder: MemoryWebDAV(["/Pipe"]).answer)
        let server = makeServer(session: session)
        let failure = LockedValue<(any Error)?>(nil)

        Task {
            do {
                try await server.upload(pipe, to: "/", force: true)
            } catch {
                failure.set(error)
            }
        }

        #expect(try await eventually(within: 10) { failure.get() != nil })
        #expect((failure.get() as? CocoaError)?.code == .fileReadUnknown)
        #expect(session.requests.isEmpty)
    }
}
