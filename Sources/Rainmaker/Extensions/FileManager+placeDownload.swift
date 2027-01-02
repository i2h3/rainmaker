// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

extension FileManager {
    ///
    /// Put the payload of a download in place, which is how ``Server/download(_:to:force:)``, ``Server/downloadAttachment(at:ofNote:to:force:)`` and the downloads of Nextcloud Assistant and of tasks end.
    ///
    /// The payload is staged next to its destination first, see ``URL/downloadStagingLocation()``.
    /// When the folder of the destination refuses that, it is staged in a folder the system offers on the same volume.
    /// An app in the App Sandbox needs this for a file somebody chose in a save panel, because it may access nothing but that file.
    /// On another volume than that of the session's temporary directory, staging copies the payload, which can take long, so only afterwards it is checked what exists at the destination by now.
    /// Everybody can read a new file when everybody can read other new files, while a replaced file keeps its permissions as far as the system allows it.
    ///
    /// - Parameters:
    ///     - payload: The temporary file the session left the payload in.
    ///     - destination: The local location of the file, in a folder which exists. A symbolic link stands for the file it leads to.
    ///     - force: Whether to replace a file which exists at the destination.
    ///     - isKept: Whether a file with the given attributes stays at the destination although `force` is set. By default, none does.
    ///
    /// - Returns: Whether the payload is in place, which is `false` only when `isKept` made a file stay.
    ///
    /// - Throws: ``RainmakerError/fileAlreadyExists(_:)`` when anything exists at the destination while `force` is `false`, or when it is a directory in any case.
    ///
    @discardableResult func placeDownload(_ payload: URL, at destination: URL, force: Bool, unless isKept: ([FileAttributeKey: Any]) -> Bool = { _ in false }) throws -> Bool {
        let path = destination.compatibilityPath(percentEncoded: false)

        // A symbolic link to the file or to its folder can lead to another volume, so the payload is staged for the location the file really has.
        let exists = fileExists(atPath: path)
        let target = exists ? destination.resolvingSymlinksInPath() : destination.deletingLastPathComponent().resolvingSymlinksInPath().appendingCompatibility(component: destination.lastPathComponent, directoryHint: .notDirectory)
        var stagingLocation = target.downloadStagingLocation()
        var stagingFolder: URL?

        // Registered before the move so that a move which fails after having written part of the payload does not leak it either.
        // Removal silently does nothing once the staged payload has been consumed or was never created in the first place, while the folder of the system always has to go.
        defer {
            try? removeItem(at: stagingFolder ?? stagingLocation)
        }

        // Only its owner can read the payload a session leaves.
        // An empty file shows whether everybody can read other new files, because the umask, which decides about that, cannot be read without changing it for the whole process for a moment.
        // It is created next to the payload, because a file in the folder of the destination cannot always be deleted again.
        // The permissions are set before the move, because whoever can write to that folder could swap the payload for a link to a private file, which would then be opened instead.
        // shortcut: the file keeps the group of the temporary folder, which gets no more rights than everybody, give it the group and the access control list of its folder once somebody downloads into a folder whose group has to change it.
        if exists == false {
            let emptyFile = payload.downloadStagingLocation().compatibilityPath(percentEncoded: false)
            createFile(atPath: emptyFile, contents: nil)

            if let permissions = try? attributesOfItem(atPath: emptyFile)[.posixPermissions] as? Int, permissions & 0o004 != 0 {
                try? setAttributes([.posixPermissions: 0o644], ofItemAtPath: payload.compatibilityPath(percentEncoded: false))
            }

            try? removeItem(atPath: emptyFile)
        }

        do {
            try moveItem(at: payload, to: stagingLocation)
        } catch CocoaError.fileWriteNoPermission {
            // This folder is only the second choice: on another volume, a new file which comes from there does not inherit the access control list of its folder, and on a network volume the folder of the system appears next to the file for a moment.
            // shortcut: a folder which refuses new files because of its own permissions gets this second attempt as well, which on another volume copies the payload for nothing, tell both cases apart by the POSIX error beneath once somebody has to wait for that.
            let folder = try url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
            stagingFolder = folder
            stagingLocation = folder.appendingCompatibility(component: target.lastPathComponent, directoryHint: .notDirectory)
            try moveItem(at: payload, to: stagingLocation)
        }

        guard force else {
            try assertFileDoesNotExist(at: destination)
            try moveItem(at: stagingLocation, to: destination)
            return true
        }

        try assertNotDirectory(at: destination)

        if fileExists(atPath: path) {
            if try isKept(attributesOfItem(atPath: target.compatibilityPath(percentEncoded: false))) {
                return false
            }

            // Replacing keeps the existing file intact until the new content is completely in place, unlike deleting it first and moving the replacement afterwards.
            _ = try replaceItemAt(target, withItemAt: stagingLocation)
            return true
        }

        // A symbolic link which leads to nothing still occupies the name, although nothing exists there for the file manager.
        if (try? destinationOfSymbolicLink(atPath: path)) != nil {
            try removeItem(at: destination)
        }

        try moveItem(at: stagingLocation, to: destination)
        return true
    }
}
