// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// About how ``Server/upload(_:to:force:chunkSize:)`` splits a large file into chunks and drives the server's chunked upload protocol with them.
///
/// These tests deliberately do not use the fixture tree: ``FixtureLocator`` keys fixtures by HTTP method and URL path only and ``URLTestSession`` never looks at the bytes of an upload, so a replayed test can neither prove that a file was split correctly nor that the headers a server needs were sent. A capturing ``MockRequesting`` is used instead, which also makes it possible to answer the way a live baseline cannot be made to, such as with an exhausted quota or without saying whether it assembled the chunks.
///
@Suite("Chunked Upload Requests") struct ChunkedUploadRequestTests {
    ///
    /// Counts occurrences across the calls of a responder, which is a `Sendable` closure and therefore cannot mutate a captured variable itself.
    ///
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0

        ///
        /// Increment the count and return the new value.
        ///
        func next() -> Int {
            lock.lock()

            defer {
                lock.unlock()
            }

            count += 1
            return count
        }
    }

    ///
    /// A local test file together with the directory it lives in and the bytes it holds.
    ///
    private struct TestFile {
        let url: URL
        let directory: URL
        let content: Data
    }

    let serverAddress = URL(string: "http://localhost/")!

    ///
    /// The modification date every test file is pinned to, so that the date the server is asked to keep is known in advance.
    ///
    let modification = Date(timeIntervalSince1970: 1_700_000_000)

    ///
    /// Answer the way a plain server answers the chunked upload of a new file: the destination does not exist yet, and every step succeeds.
    ///
    static func defaultAnswer(for request: URLRequest) -> (body: Data, statusCode: Int, headerFields: [String: String]?) {
        switch request.httpMethod {
            case "PROPFIND":
                (Data(), 404, nil)
            case "MKCOL", "PUT", "MOVE":
                (Data(), 201, nil)
            case "DELETE":
                (Data(), 204, nil)
            default:
                (Data(), 500, nil)
        }
    }

    ///
    /// Build a server whose session is the given mock.
    ///
    private func makeServer(session: any Requesting) -> Server {
        Server(address: serverAddress, password: "admin", user: "admin", session: session, userAgent: "RainmakerTests")
    }

    ///
    /// Build a session which takes an upload of a new file named `Large.bin` and lists it with the given size from then on.
    /// It answers with the given status when the chunks of another upload are to take its place.
    ///
    private func makeSession(listingNewFileWithSize size: Int, answeringReplacementWith statusCode: Int = 204) -> MockRequesting {
        let lookups = Counter()

        return MockRequesting { request in
            if request.httpMethod == "MOVE", request.value(forHTTPHeaderField: "Overwrite") == "T" {
                return (Data(), statusCode, nil)
            }

            if request.httpMethod == "PROPFIND", lookups.next() > 1 {
                return (Data(multistatus([multistatusItem("/remote.php/dav/files/admin/Large.bin", size: String(size), entityTag: "arrived")]).utf8), 207, nil)
            }

            return Self.defaultAnswer(for: request)
        }
    }

    ///
    /// Build a session which holds an older file named `Large.bin` and answers with the given status to a chunk which names it.
    ///
    private func makeSession(replacingFileAndAnsweringEmptyChunkWith statusCode: Int) -> MockRequesting {
        MockRequesting { request in
            switch request.httpMethod {
                case "PROPFIND":
                    (Data(multistatus([multistatusItem("/remote.php/dav/files/admin/Large.bin")]).utf8), 207, nil)
                case "PUT" where request.value(forHTTPHeaderField: "Destination") != nil:
                    (Data(), statusCode, nil)
                default:
                    Self.defaultAnswer(for: request)
            }
        }
    }

    ///
    /// Write a file of the given size whose bytes follow a pattern, so that a reassembly can be checked byte for byte, and pin its modification date.
    ///
    private func makeFile(named name: String, size: Int) throws -> TestFile {
        let directory = FileManager.default.temporaryDirectory.appendingCompatibility(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var content = Data(count: size)

        content.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) in
            for index in 0 ..< size {
                buffer[index] = UInt8(truncatingIfNeeded: (index &* 31) &+ (index >> 12))
            }
        }

        let url = directory.appendingCompatibility(component: name)
        try content.write(to: url)
        try FileManager.default.setAttributes([.modificationDate: modification], ofItemAtPath: url.compatibilityPath(percentEncoded: false))

        return TestFile(url: url, directory: directory, content: content)
    }

    ///
    /// The names of the chunks which are staged in the temporary folder at the moment, also by other tests.
    ///
    private func stagedChunks() throws -> Set<String> {
        try Set(FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.compatibilityPath(percentEncoded: false)).filter { $0.hasPrefix(".rainmaker-") && $0.hasSuffix(".chunk") })
    }

    ///
    /// The decoded path of a captured request.
    ///
    private func path(of request: URLRequest) -> String? {
        request.url?.compatibilityPath(percentEncoded: false)
    }

    // MARK: - Splitting

    @Test("Chunked Upload Below The User ID")
    func belowUserId() async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)
        let session = MockRequesting(responder: Self.defaultAnswer(for:))
        let server = Server(address: serverAddress, password: "secret", user: "jane@example.com", userId: "jane", session: session)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        try await server.upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)

        let steps = session.requests.filter { ["MKCOL", "PUT", "MOVE"].contains($0.httpMethod) }
        #expect(steps.map(\.httpMethod) == ["MKCOL", "PUT", "PUT", "MOVE"])
        #expect(steps.allSatisfy { path(of: $0)?.hasPrefix("/remote.php/dav/uploads/jane/") == true })
        #expect(steps.allSatisfy { $0.value(forHTTPHeaderField: "Destination") == "http://localhost/remote.php/dav/files/jane/Large.bin" })
    }

    @Test("Large File Is Sent In Chunks")
    func chunkedSequence() async throws {
        let size = 2 * Server.minimumChunkSize + 1
        let file = try makeFile(named: "Large.bin", size: size)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let session = MockRequesting(responder: Self.defaultAnswer)
        let server = makeServer(session: session)
        try await server.upload(file.url, to: "/Documents", force: false, chunkSize: Server.minimumChunkSize)

        let requests = session.requests
        let transfer = try #require(path(of: requests[1]))
        let destination = server.webDAVAddress.appendingCompatibility(path: "/Documents/Large.bin").absoluteString

        #expect(requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "PUT", "PUT", "MOVE", "PROPFIND"])
        #expect(path(of: requests[0]) == "/remote.php/dav/files/admin/Documents/Large.bin")
        #expect(transfer.hasPrefix("/remote.php/dav/uploads/admin/"))
        #expect(path(of: requests[2]) == transfer + "/1")
        #expect(path(of: requests[3]) == transfer + "/2")
        #expect(path(of: requests[4]) == transfer + "/3")
        #expect(path(of: requests[5]) == transfer + "/.file")

        // Every request of the transfer names the destination of a new file, which is where a server backed by an object storage streams the chunks to, and every chunk and the final move name the total size, which the server checks the assembled file against.
        for request in requests[1 ... 5] {
            #expect(request.value(forHTTPHeaderField: "Destination") == destination)
        }

        for request in requests[2 ... 5] {
            #expect(request.value(forHTTPHeaderField: "OC-Total-Length") == String(size))
        }

        for request in requests[2 ... 4] {
            #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/octet-stream")
        }

        // The chunks are the file, in order and without a byte missing or repeated, with only the last one shorter than the chunk size.
        let chunks = requests[2 ... 4].compactMap(\.httpBody)
        #expect(chunks.map(\.count) == [Server.minimumChunkSize, Server.minimumChunkSize, 1])
        #expect(chunks.reduce(Data(), +) == file.content)

        // Assembling carries the modification date the way a single request does, and asks the server not to replace anything.
        #expect(requests[5].value(forHTTPHeaderField: "X-OC-Mtime") == "1700000000")
        #expect(requests[5].value(forHTTPHeaderField: "Overwrite") == "F")

        // Only the server's assembling takes long enough to need more time than the 60 seconds every request has by default.
        #expect(requests[5].timeoutInterval == Server.assemblyTimeout(forTotalSize: Int64(size)))
        #expect(requests[0 ... 4].allSatisfy { $0.timeoutInterval == 60 })
    }

    @Test("A Transfer Never Undoes What Somebody Else Does To The Destination Meanwhile, Not Even With Force", arguments: [(false, false, 412), (false, true, 412), (true, true, 412), (true, true, 404)])
    func changedDestination(exists: Bool, force: Bool, statusCode: Int) async throws {
        let file = try makeFile(named: "Large (1).bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        // Nextcloud answers `412` when it holds another version by the time the chunks are assembled, and `404` when the one to replace is gone.
        let session = MockRequesting { request in
            switch request.httpMethod {
                case "PROPFIND" where exists:
                    (Data(multistatus([multistatusItem("/remote.php/dav/files/admin/Large (1).bin", entityTag: "older")]).utf8), 207, nil)
                case "MOVE":
                    (Data(), statusCode, nil)
                default:
                    Self.defaultAnswer(for: request)
            }
        }

        let server = makeServer(session: session)
        let destination = server.webDAVAddress.appendingCompatibility(path: "/Large (1).bin")

        await #expect(throws: force ? RainmakerError.destinationChanged(destination) : .fileAlreadyExists(destination)) {
            try await server.upload(file.url, to: "/", force: force, chunkSize: Server.minimumChunkSize)
        }

        // The server may replace the version which was looked up and no other one, or nothing when there was none.
        let move = try #require(session.requests.first { $0.httpMethod == "MOVE" })
        #expect(move.value(forHTTPHeaderField: "Overwrite") == (exists ? "T" : "F"))
        #expect(move.value(forHTTPHeaderField: "If") == (exists ? #"<http://localhost/remote.php/dav/files/admin/Large%20(1).bin> (["older"])"# : nil))
    }

    @Test("A Transfer Does Not Mind When The Same Version Arrives Meanwhile")
    func arrivedDestination() async throws {
        let size = Server.minimumChunkSize + 1
        let file = try makeFile(named: "Large.bin", size: size)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        // The server completes an earlier upload of the file, which ended with a timeout, while this one sends the chunks again.
        let lookups = Counter()
        let session = MockRequesting { request in
            switch request.httpMethod {
                case "PROPFIND" where lookups.next() == 2:
                    (Data(multistatus([multistatusItem("/remote.php/dav/files/admin/Large.bin", size: String(size))]).utf8), 207, nil)
                case "MOVE":
                    (Data(), 412, nil)
                default:
                    Self.defaultAnswer(for: request)
            }
        }

        try await makeServer(session: session).upload(file.url, to: "/", force: true, chunkSize: Server.minimumChunkSize)

        #expect(session.requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "PUT", "MOVE", "DELETE", "PROPFIND"])
    }

    @Test("Small File Is Sent In One Request")
    func smallFile() async throws {
        let file = try makeFile(named: "Small.bin", size: 4096)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let session = MockRequesting(responder: Self.defaultAnswer)
        try await makeServer(session: session).upload(file.url, to: "/", force: false, chunkSize: Server.defaultChunkSize)

        let requests = session.requests
        #expect(requests.map(\.httpMethod) == ["PROPFIND", "PUT"])
        #expect(path(of: requests[1]) == "/remote.php/dav/files/admin/Small.bin")
        #expect(requests[1].value(forHTTPHeaderField: "Destination") == nil)
        #expect(requests[1].httpBody == file.content)
    }

    @Test("File Of Exactly The Chunk Size Is Sent In One Request")
    func fileOfChunkSize() async throws {
        let file = try makeFile(named: "Exact.bin", size: Server.minimumChunkSize)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let session = MockRequesting(responder: Self.defaultAnswer)
        try await makeServer(session: session).upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)

        #expect(session.requests.map(\.httpMethod) == ["PROPFIND", "PUT"])
    }

    @Test("Chunk Size Below The Minimum Is Raised")
    func minimumChunkSize() async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 4096)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let session = MockRequesting(responder: Self.defaultAnswer)
        try await makeServer(session: session).upload(file.url, to: "/", force: false, chunkSize: 1)

        // Two chunks rather than millions: the requested size is raised to the smallest one an object storage accepts.
        let requests = session.requests
        #expect(requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "PUT", "MOVE", "PROPFIND"])
        #expect(requests[2].httpBody?.count == Server.minimumChunkSize)
        #expect(requests[3].httpBody?.count == 4096)
    }

    @Test("Chunk Size Grows With Very Large Files")
    func chunkCountLimit() {
        let hundredGibibytes: Int64 = 100 * 1024 * 1024 * 1024

        // Ten thousand chunks of the default size fall just short of 100 GiB, so a file of that size needs slightly larger chunks to fit.
        #expect(Server.effectiveChunkSize(for: hundredGibibytes, requested: Server.defaultChunkSize) == 10_737_419)
        #expect(Server.effectiveChunkSize(for: 1, requested: Server.defaultChunkSize) == Int64(Server.defaultChunkSize))
        #expect(Server.effectiveChunkSize(for: 1, requested: 1) == Int64(Server.minimumChunkSize))
        #expect(Server.effectiveChunkSize(for: 1, requested: 3 * Server.defaultChunkSize) == Int64(3 * Server.defaultChunkSize))
    }

    @Test("Assembly Timeout Grows With The File Size", arguments: [(0, 300), (1_000_000_000, 300), (2_000_000_000, 360), (5_000_000_000, 900), (10_000_000_000, 1800), (100 * 1024 * 1024 * 1024, 1800), (Int64.max, 1800)] as [(Int64, TimeInterval)])
    func assemblyTimeout(size: Int64, timeout: TimeInterval) {
        #expect(Server.assemblyTimeout(forTotalSize: size) == timeout)
    }

    // MARK: - Transfer Folder

    @Test("Every Attempt Stages Its Chunks In A Folder Of Its Own")
    func repeatedUpload() async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        // The server does not say whether it assembled the chunks of the first attempt, so it may still be reading them.
        let moves = Counter()
        let session = MockRequesting { request in
            if request.httpMethod == "MOVE", moves.next() == 1 {
                throw URLError(.timedOut)
            }

            return Self.defaultAnswer(for: request)
        }

        let server = makeServer(session: session)

        await #expect(throws: URLError(.timedOut)) {
            try await server.upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)
        }

        try await server.upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)

        // Both attempts send the same version of the file to the same place, but the second one never touches the chunks of the first.
        let requests = session.requests
        #expect(requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "PUT", "MOVE", "PROPFIND", "MKCOL", "PUT", "PUT", "MOVE", "PROPFIND"])

        let first = try #require(path(of: requests[1]))
        let second = try #require(path(of: requests[6]))
        #expect(first != second)
        #expect(requests[7 ... 9].compactMap(path(of:)) == [second + "/1", second + "/2", second + "/.file"])
    }

    @Test("Folder Which A Proxy Asked For Twice Is Used")
    func repeatedCreation() async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let session = MockRequesting { $0.httpMethod == "MKCOL" ? (Data(), 405, nil) : Self.defaultAnswer(for: $0) }
        try await makeServer(session: session).upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)

        #expect(session.requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "PUT", "MOVE", "PROPFIND"])
    }

    @Test("Refused Folder Ends The Upload")
    func refusedCreation() async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let session = MockRequesting { $0.httpMethod == "MKCOL" ? (Data(), 503, nil) : Self.defaultAnswer(for: $0) }

        await #expect(throws: RainmakerError.unexpectedStatus(code: 503)) {
            try await makeServer(session: session).upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)
        }

        #expect(session.requests.map(\.httpMethod) == ["PROPFIND", "MKCOL"])
    }

    // MARK: - Object Storage

    @Test("Stored Chunk Is Not Always Answered With 201", arguments: [200, 204])
    func storedChunk(statusCode: Int) async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let session = MockRequesting { $0.httpMethod == "PUT" ? (Data(), statusCode, nil) : Self.defaultAnswer(for: $0) }
        try await makeServer(session: session).upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)

        #expect(session.requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "PUT", "MOVE", "PROPFIND"])
    }

    @Test("Page In Place Of The Answer To A Chunk Ends The Upload")
    func pageInPlaceOfAnswer() async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let session = MockRequesting { $0.httpMethod == "PUT" ? (Data("<html>".utf8), 200, nil) : Self.defaultAnswer(for: $0) }

        await #expect(throws: RainmakerError.unexpectedStatus(code: 200)) {
            try await makeServer(session: session).upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)
        }
    }

    @Test("Existing File Is Only Named Along With An Empty Chunk And In The Last Request", arguments: [201, 412])
    func replacedFile(statusCode: Int) async throws {
        let size = Server.minimumChunkSize + 1
        let file = try makeFile(named: "Large.bin", size: size)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        // A server which streams chunks into an object storage refuses the empty one with `412`.
        let session = makeSession(replacingFileAndAnsweringEmptyChunkWith: statusCode)
        try await makeServer(session: session).upload(file.url, to: "/", force: true, chunkSize: Server.minimumChunkSize)

        let requests = session.requests
        try #require(requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "PUT", "PUT", "MOVE"])
        #expect(requests.map { $0.value(forHTTPHeaderField: "Destination") != nil } == [false, false, true, false, false, true])

        // The empty chunk names the size which has to fit into the quota, and never has the name of another one.
        #expect(requests[2].value(forHTTPHeaderField: "OC-Total-Length") == String(size))
        #expect(requests[2].httpBody?.isEmpty == true)
        #expect(requests[2 ... 4].map(\.url?.lastPathComponent) == ["3", "1", "2"])
        #expect(requests[3 ... 4].compactMap(\.httpBody).reduce(Data(), +) == file.content)
    }

    @Test("Existing File Which Exceeds The Quota Is Refused Before It Is Sent")
    func replacedFileAboveQuota() async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let session = makeSession(replacingFileAndAnsweringEmptyChunkWith: 507)

        await #expect(throws: RainmakerError.unexpectedStatus(code: 507)) {
            try await makeServer(session: session).upload(file.url, to: "/", force: true, chunkSize: Server.minimumChunkSize)
        }

        #expect(session.requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "DELETE"])
    }

    @Test("New File The Server Takes For Empty Is Sent Again")
    func emptyArrival() async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let session = makeSession(listingNewFileWithSize: 0)
        try await makeServer(session: session).upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)

        let requests = session.requests
        try #require(requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "PUT", "MOVE", "PROPFIND", "MKCOL", "PUT", "PUT", "PUT", "MOVE"])

        // The whole file is sent again, and it replaces the empty one and no other version.
        #expect(requests[8 ... 9].compactMap(\.httpBody).reduce(Data(), +) == file.content)
        #expect(requests[10].value(forHTTPHeaderField: "Overwrite") == "T")
        #expect(requests[10].value(forHTTPHeaderField: "If") == #"<http://localhost/remote.php/dav/files/admin/Large.bin> (["arrived"])"#)
    }

    @Test("New File Which Is Not Empty Is Not Sent Again, Not Even In Place Of What Somebody Else Has Saved Since", arguments: [Server.minimumChunkSize + 1, 1])
    func completeArrival(size: Int) async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let session = makeSession(listingNewFileWithSize: size)
        try await makeServer(session: session).upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)

        #expect(session.requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "PUT", "MOVE", "PROPFIND"])
    }

    @Test("Upload Of A New File Fails When Somebody Else Replaces The Empty One Meanwhile")
    func changedArrival() async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let server = makeServer(session: makeSession(listingNewFileWithSize: 0, answeringReplacementWith: 412))

        await #expect(throws: RainmakerError.fileAlreadyExists(server.webDAVAddress.appendingCompatibility(path: "/Large.bin"))) {
            try await server.upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)
        }
    }

    @Test("Upload Of A New File Fails When The Server Does Not Say Whether It Is Empty")
    func unknownArrival() async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let lookups = Counter()
        let session = MockRequesting { request in
            if request.httpMethod == "PROPFIND", lookups.next() == 2 {
                throw URLError(.networkConnectionLost)
            }

            return Self.defaultAnswer(for: request)
        }

        await #expect(throws: URLError(.networkConnectionLost)) {
            try await makeServer(session: session).upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)
        }
    }

    // MARK: - Failures

    @Test("Failed Chunk Removes The Transfer")
    func failedChunk() async throws {
        let file = try makeFile(named: "Large.bin", size: 2 * Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        // The account runs out of quota on the second chunk.
        let session = MockRequesting { request in
            if request.httpMethod == "PUT", request.url?.lastPathComponent == "2" {
                return (Data(), 507, nil)
            }

            return Self.defaultAnswer(for: request)
        }

        await #expect(throws: RainmakerError.unexpectedStatus(code: 507)) {
            try await makeServer(session: session).upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)
        }

        // Nothing is assembled, and the folder is removed rather than left to occupy storage until the server expires it.
        let requests = session.requests
        #expect(requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "PUT", "DELETE"])
        #expect(requests.last?.url == requests[1].url)
    }

    @Test("Cancelled Chunk Still Removes The Transfer")
    func cancelledChunk() async throws {
        let file = try makeFile(named: "Large.bin", size: 2 * Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let session = SuspendingRequesting(suspending: { $0.httpMethod == "PUT" && $0.url?.lastPathComponent == "2" }, through: MockRequesting(responder: Self.defaultAnswer))
        let server = makeServer(session: session)

        let upload = Task {
            try await server.upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)
        }

        #expect(try await eventually { session.suspendedCount == 1 })
        upload.cancel()

        let result = await upload.result
        let error = #expect(throws: URLError.self) {
            try result.get()
        }

        #expect(error?.code == .cancelled)

        // The removal has been answered by the time the upload ends, because the process may end with it.
        let requests = session.answering.requests
        #expect(requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "DELETE"])
        #expect(requests.last?.url == requests[1].url)

        // The staged copies are gone, the one of the cancelled chunk included.
        #expect(session.uploadSources.count == 2)
        #expect(session.uploadSources.allSatisfy { FileManager.default.fileExists(atPath: $0.compatibilityPath(percentEncoded: false)) == false })
    }

    @Test("Upload From A Cancelled Task Stages Nothing")
    func uploadFromCancelledTask() async throws {
        let file = try makeFile(named: "Large.bin", size: 2 * Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        // The mock answers requests from a cancelled task, so it is the copying of a chunk which has to notice the cancellation.
        let session = MockRequesting(responder: Self.defaultAnswer)
        let server = makeServer(session: session)
        let stagedBefore = try stagedChunks()

        let upload = Task {
            while Task.isCancelled == false {
                await Task.yield()
            }

            try await server.upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)
        }

        upload.cancel()

        let result = await upload.result

        #expect(throws: CancellationError.self) {
            try result.get()
        }

        #expect(session.requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "DELETE"])
        #expect(session.uploadSources.isEmpty)

        // Other tests stage chunks at the same time but remove them again, while one left behind here would stay.
        #expect(try await eventually { (try? stagedChunks().subtracting(stagedBefore).isEmpty) == true })
    }

    @Test("Cancellation After The Last Chunk Still Removes The Transfer")
    func cancellationAfterLastChunk() async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let session = MockRequesting { request in
            if request.httpMethod == "PUT", request.url?.lastPathComponent == "2" {
                withUnsafeCurrentTask { $0?.cancel() }
            }

            return Self.defaultAnswer(for: request)
        }

        let server = makeServer(session: session)

        let upload = Task {
            try await server.upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)
        }

        let result = await upload.result

        #expect(throws: CancellationError.self) {
            try result.get()
        }

        // The server is not asked to assemble the chunks, which would leave open what becomes of them.
        #expect(session.requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "PUT", "DELETE"])
    }

    @Test("Cancellation During A Refusal Still Removes The Transfer")
    func cancellationDuringRefusal() async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let answering = MockRequesting { request in
            guard request.httpMethod == "MOVE" else {
                return Self.defaultAnswer(for: request)
            }

            withUnsafeCurrentTask { $0?.cancel() }
            return (Data(), 400, nil)
        }

        // Nothing is suspended, but a request of the cancelled task fails as it does with a session.
        let server = makeServer(session: SuspendingRequesting(suspending: { _ in false }, through: answering))

        let upload = Task {
            try await server.upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)
        }

        let result = await upload.result

        #expect(throws: RainmakerError.unexpectedStatus(code: 400)) {
            try result.get()
        }

        #expect(answering.requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "PUT", "MOVE", "DELETE"])
    }

    @Test("Removal Without An Answer Does Not Keep The Upload From Ending")
    func unansweredRemoval() async throws {
        let server = makeServer(session: MockRequesting(responder: Self.defaultAnswer))
        let isFinished = LockedValue(false)

        Task {
            await server.cleanUp(within: 0.05) { try await Task.sleep(nanoseconds: 3_600_000_000_000) }
            isFinished.set(true)
        }

        #expect(try await eventually { isFinished.get() })
    }

    @Test("Chunks Are Only Removed When The Server Refuses To Assemble Them", arguments: [(400, true), (403, true), (404, false), (408, false), (409, true), (412, true), (415, true), (423, false), (429, false), (500, false), (502, false), (503, false), (504, false), (507, false)])
    func failedAssembly(statusCode: Int, removesChunks: Bool) async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let session = MockRequesting { $0.httpMethod == "MOVE" ? (Data(), statusCode, nil) : Self.defaultAnswer(for: $0) }
        let server = makeServer(session: session)

        let expectedError: RainmakerError = switch statusCode {
            case 409:
                .notFound
            case 412:
                .destinationChanged(server.webDAVAddress.appendingCompatibility(path: "/Large.bin"))
            default:
                .unexpectedStatus(code: statusCode)
        }

        await #expect(throws: expectedError) {
            try await server.upload(file.url, to: "/", force: true, chunkSize: Server.minimumChunkSize)
        }

        // After the other statuses the server may still be reading the chunks, and would put a file in place which is cut off without them.
        let requests = session.requests
        #expect(requests[..<5].map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "PUT", "MOVE"])

        // It is the folder of the chunks which is removed, not the destination.
        #expect(requests.filter { $0.httpMethod == "DELETE" }.map(\.url) == (removesChunks ? [requests[1].url] : []))
    }

    @Test("Chunks Are Left To The Server When It Does Not Answer Whether It Assembled Them", arguments: [URLError.Code.timedOut, .networkConnectionLost, .cancelled])
    func unansweredAssembly(code: URLError.Code) async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        let session = MockRequesting { request in
            if request.httpMethod == "MOVE" {
                throw URLError(code)
            }

            return Self.defaultAnswer(for: request)
        }

        await #expect(throws: URLError(code)) {
            try await makeServer(session: session).upload(file.url, to: "/", force: true, chunkSize: Server.minimumChunkSize)
        }

        #expect(session.requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "PUT", "MOVE"])
    }

    @Test("Changed Source Is Not Assembled")
    func changedSource() async throws {
        let file = try makeFile(named: "Large.bin", size: 2 * Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        // The file grows while its first chunk is on the wire.
        let source = file.url
        let session = MockRequesting { request in
            if request.httpMethod == "PUT", request.url?.lastPathComponent == "1", let handle = try? FileHandle(forWritingTo: source) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: Data([0]))
                try? handle.close()
            }

            return Self.defaultAnswer(for: request)
        }

        await #expect(throws: RainmakerError.sourceChanged(file.url)) {
            try await makeServer(session: session).upload(file.url, to: "/", force: false, chunkSize: Server.minimumChunkSize)
        }

        // Every chunk of the original size is sent, but the server is never asked to assemble them.
        let requests = session.requests
        #expect(requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "PUT", "PUT", "DELETE"])
    }

    @Test("Missing Destination Directory Surfaces As Not Found")
    func missingParent() async throws {
        let file = try makeFile(named: "Large.bin", size: Server.minimumChunkSize + 1)

        defer {
            try? FileManager.default.removeItem(at: file.directory)
        }

        // The server looks for the directory with every chunk.
        let session = MockRequesting { $0.httpMethod == "PUT" ? (Data(), 404, nil) : Self.defaultAnswer(for: $0) }

        await #expect(throws: RainmakerError.notFound) {
            try await makeServer(session: session).upload(file.url, to: "/Missing", force: false, chunkSize: Server.minimumChunkSize)
        }

        #expect(session.requests.map(\.httpMethod) == ["PROPFIND", "MKCOL", "PUT", "DELETE"])
    }
}
