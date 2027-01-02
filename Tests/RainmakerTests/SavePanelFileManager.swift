// SPDX-FileCopyrightText: 2027 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A `FileManager` which refuses to move anything next to a file, as the App Sandbox does in an app which may access nothing but this file, because somebody chose it in a save panel.
///
/// ``DownloadPlacementTests`` use it, because the App Sandbox is for a whole process, which cannot leave it again.
///
final class SavePanelFileManager: FileManager, @unchecked Sendable {
    ///
    /// The file somebody chose.
    ///
    private let chosenFile: URL

    ///
    /// The folders the system offered for staging instead, by the file they are for.
    ///
    private(set) var stagingFolders = [URL?: URL]()

    ///
    /// Create a file manager for the given file.
    ///
    /// - Parameters:
    ///     - chosenFile: The file somebody chose.
    ///
    init(chosenFile: URL) {
        self.chosenFile = chosenFile
        super.init()
    }

    override func moveItem(at source: URL, to destination: URL) throws {
        if destination != chosenFile, destination.deletingLastPathComponent() == chosenFile.deletingLastPathComponent() {
            throw CocoaError(.fileWriteNoPermission)
        }

        try super.moveItem(at: source, to: destination)
    }

    override func url(for directory: SearchPathDirectory, in domain: SearchPathDomainMask, appropriateFor url: URL?, create shouldCreate: Bool) throws -> URL {
        let folder = try super.url(for: directory, in: domain, appropriateFor: url, create: shouldCreate)
        stagingFolders[url] = folder
        return folder
    }
}
