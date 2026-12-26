// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

extension FileManager {
    ///
    /// Throw ``RainmakerError/fileAlreadyExists(_:)`` when anything exists at the given location, which is what ``Server`` checks before it downloads a file it must not replace.
    ///
    /// This includes a symbolic link which leads to nothing, for which `fileExists(atPath:)` returns `false` although no file can be moved there.
    ///
    /// - Parameters:
    ///     - location: The local location to check.
    ///
    func assertFileDoesNotExist(at location: URL) throws {
        if (try? attributesOfItem(atPath: location.compatibilityPath(percentEncoded: false))) != nil {
            throw RainmakerError.fileAlreadyExists(location)
        }
    }
}
