// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// About what the last step every download shares does with a file which appears at the destination only after the payload was staged, and with a symbolic link to a file.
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
}
