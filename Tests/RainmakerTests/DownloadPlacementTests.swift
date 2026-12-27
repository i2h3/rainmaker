// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// About what the last step every download shares does with a file which appears at the destination only after the payload was staged.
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
}
