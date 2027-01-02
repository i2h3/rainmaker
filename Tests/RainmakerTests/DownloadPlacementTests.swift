// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// About what the last step every download shares does with a file which appears at the destination only after the payload was staged, and with a symbolic link to a file.
/// It is also about who can read the file, and about the App Sandbox.
///
/// ``FileTransferRequestTests`` covers what appears earlier, while the payload is still on its way.
///
@Suite("Download Placement") struct DownloadPlacementTests: TransferTesting {
    @Test("A file which appears while the payload is staged is not replaced without force")
    func interveningFile() throws {
        let folder = try makeFolder(["Payload": "remote"])
        let file = folder.appendingPathComponent("Plan.txt")

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let fileManager = InterveningFileManager {
            try Data("local".utf8).write(to: file)
        }

        #expect(throws: RainmakerError.fileAlreadyExists(file)) {
            try fileManager.placeDownload(folder.appendingPathComponent("Payload"), at: file, force: false)
        }

        // The staged payload is gone as well.
        #expect(try contents(of: folder) == ["Plan.txt"])
        #expect(try text(of: file) == "local")
    }

    @Test("A file which appears while the payload is staged is replaced with force, unless the caller keeps it", arguments: [false, true])
    func interveningFileWithForce(isKept: Bool) throws {
        let folder = try makeFolder(["Payload": "remote"])
        let file = folder.appendingPathComponent("Plan.txt")

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        let fileManager = InterveningFileManager {
            try Data("local".utf8).write(to: file)
        }

        // The size proves that the caller decides about the file which appeared.
        let isPlaced = try fileManager.placeDownload(folder.appendingPathComponent("Payload"), at: file, force: true) { attributes in
            isKept && attributes[.size] as? Int == 5
        }

        #expect(isPlaced == (isKept == false))
        #expect(try contents(of: folder) == ["Plan.txt"])
        #expect(try text(of: file) == (isKept ? "local" : "remote"))
    }

    @Test("With force, the file a symbolic link leads to is replaced rather than the link, unless the caller keeps it", arguments: [false, true])
    func linkToFile(isKept: Bool) throws {
        let folder = try makeFolder(["Payload": "remote", "Elsewhere/Plan.txt": "local"])
        let target = folder.appendingPathComponent("Elsewhere/Plan.txt")
        let link = folder.appendingPathComponent("Plan.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        // The payload is staged next to the target, which can be on another volume than the link.
        let fileManager = InterveningFileManager {
            let files = try contents(of: folder.appendingPathComponent("Elsewhere"))
            #expect(files.count == 2)
        }

        // The size proves that the caller decides about the target rather than about the link.
        let isPlaced = try fileManager.placeDownload(folder.appendingPathComponent("Payload"), at: link, force: true) { attributes in
            isKept && attributes[.size] as? Int == 5
        }

        #expect(isPlaced == (isKept == false))
        #expect(try contents(of: folder) == ["Elsewhere", "Elsewhere/Plan.txt", "Plan.txt"])
        #expect(try text(of: target) == (isKept ? "local" : "remote"))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == target.path)
    }

    @Test("A file somebody chose in a save panel can be written, although the App Sandbox refuses everything next to it", arguments: [false, true], ["Elsewhere", "Link"])
    func chosenFile(isReplaced: Bool, folderName: String) throws {
        let folder = try makeFolder(["Payload": "remote", "Elsewhere/Other.txt": "local"])
        let file = folder.appendingPathComponent("Elsewhere/Plan.txt")
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("Link"), withDestinationURL: file.deletingLastPathComponent())

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        if isReplaced {
            try Data("local".utf8).write(to: file)
        }

        let fileManager = SavePanelFileManager(chosenFile: file)
        try fileManager.placeDownload(folder.appendingPathComponent("Payload"), at: folder.appendingPathComponent(folderName).appendingPathComponent("Plan.txt"), force: isReplaced)

        #expect(try contents(of: folder) == ["Elsewhere", "Elsewhere/Other.txt", "Elsewhere/Plan.txt", "Link"])
        #expect(try text(of: file) == "remote")

        // The system goes by the location it is asked about and does not notice that a symbolic link leads to another volume.
        #expect(fileManager.stagingFolders.keys.map(\.?.path) == [file.path])
        #expect(fileManager.stagingFolders.values.allSatisfy { FileManager.default.fileExists(atPath: $0.path) == false })
    }

    @Test("A folder which refuses every new file refuses a download as well, and nothing of it is left")
    func refusedFile() throws {
        let folder = try makeFolder(["Payload": "remote"])

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        // Somebody chose another file.
        let fileManager = SavePanelFileManager(chosenFile: folder.appendingPathComponent("Other.txt"))

        let error = try #require(throws: CocoaError.self) {
            try fileManager.placeDownload(folder.appendingPathComponent("Payload"), at: folder.appendingPathComponent("Plan.txt"), force: false)
        }

        #expect(error.code == .fileWriteNoPermission)
        #expect(try contents(of: folder).isEmpty)
        #expect(fileManager.stagingFolders.values.allSatisfy { FileManager.default.fileExists(atPath: $0.path) == false })
    }

    @Test("Everybody can read a new file when everybody can read other new files, while only its owner can ever read the new content of a private file", .serialized, arguments: [(0o022, false, 0o644), (0o002, false, 0o644), (0o027, false, 0o600), (0o077, false, 0o600), (0o022, true, 0o600)] as [(mode_t, Bool, Int)])
    func permissions(mask: mode_t, isReplaced: Bool, expected: Int) throws {
        // The umask is that of the whole process. Tests running at the same time do not notice, because the owner can read their files with each of these.
        let previousMask = umask(mask)

        defer {
            umask(previousMask)
        }

        let folder = try makeFolder(["Payload": "remote"])
        let payload = folder.appendingPathComponent("Payload")
        let file = folder.appendingPathComponent("Plan.txt")

        defer {
            try? FileManager.default.removeItem(at: folder)
        }

        func permissions(of name: String) throws -> Int? {
            try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path)[.posixPermissions] as? Int
        }

        // This is how a session leaves it.
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: payload.path)

        if isReplaced {
            try FileManager.default.copyItem(at: payload, to: file)
        }

        // The caller is asked right before the file is replaced, while the new content is staged next to it.
        try FileManager.default.placeDownload(payload, at: file, force: isReplaced) { _ in
            let staged = try? contents(of: folder).first { $0.hasSuffix(".download") }.flatMap(permissions)
            #expect(staged == expected)
            return false
        }

        #expect(try permissions(of: "Plan.txt") == expected)
        #expect(try contents(of: folder) == ["Plan.txt"])
        #expect(try text(of: file) == "remote")
    }
}
