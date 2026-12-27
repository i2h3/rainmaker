// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A `FileManager` which lets something happen right after it moved the first item, as somebody else may save a file while the payload of a download is copied to another volume.
///
/// ``DownloadPlacementTests`` use it, because on a single volume staging a payload takes too little time to interfere otherwise.
///
final class InterveningFileManager: FileManager, @unchecked Sendable {
    ///
    /// What happens after the first move, or `nil` once it did.
    ///
    private var intervention: (() throws -> Void)?

    ///
    /// Create a file manager with the given intervention.
    ///
    /// - Parameters:
    ///     - intervention: What happens after the first move.
    ///
    init(intervention: @escaping () throws -> Void) {
        self.intervention = intervention
        super.init()
    }

    override func moveItem(at source: URL, to destination: URL) throws {
        try super.moveItem(at: source, to: destination)
        let intervention = intervention
        self.intervention = nil
        try intervention?()
    }
}
