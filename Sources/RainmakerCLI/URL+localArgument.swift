// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import ArgumentParser
import Foundation

extension URL {
    ///
    /// Create the URL of the local item an argument names, such as ``Upload/source`` and ``Download/destination``.
    ///
    /// `URL(fileURLWithPath:)` alone takes a leading `~` for a name rather than for the home directory.
    /// It also removes `..` from the text of a relative path, but not from that of an absolute one, while the system goes to the parent of the directory a symbolic link before it leads to. Without the current directory in front, `bin/../output` would therefore be another folder than for every other command when `bin` is a link.
    ///
    /// - Parameters:
    ///     - argument: The path as it was given.
    ///     - directory: The path of the directory a relative path starts from. Defaults to the current directory, whose path is empty when the system cannot tell it, for example because it was deleted.
    ///
    /// - Throws: A `ValidationError` for a relative path when `directory` is empty, because the path would start from the root folder instead and name an item nobody meant.
    ///
    init(localArgument argument: String, in directory: String = FileManager.default.currentDirectoryPath) throws {
        let path = (argument as NSString).expandingTildeInPath

        // The slash is looked for among the scalars, because it makes one character with a combining mark a name may start with.
        if path.unicodeScalars.first == "/" {
            self.init(fileURLWithPath: path)
            return
        }

        guard directory.isEmpty == false else {
            throw ValidationError("The current directory cannot be found, which the relative path \"\(argument)\" starts from. Use an absolute path instead.")
        }

        self.init(fileURLWithPath: directory + "/" + path)
    }
}
