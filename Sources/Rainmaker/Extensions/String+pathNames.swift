// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

extension String {
    ///
    /// The names this path consists of, such as `["Foo", "Bar"]` for `"/Foo/Bar/"`, which ``Server`` compares, counts and shortens paths by when it matches local with remote items.
    ///
    /// Needless slashes, `.` and `..` are resolved like the server does it, so that `"/Foo/Bar/"`, `"Foo//Bar"`, `"./Foo/Bar"` and `"Foo/Baz/../Bar"` all consist of the same names.
    /// A path which kept one of them would match no item the server lists, and a forced upload would take everything in the folder for orphaned.
    ///
    /// The path is cut between Unicode scalars rather than between characters, because a name may start with a combining mark, which Swift takes for one character together with the slash before it.
    /// Two names which only differ in whether an accented letter is composed or decomposed are equal, as they are on the volumes of Apple's platforms.
    ///
    var pathNames: [String] {
        unicodeScalars.split(separator: "/").reduce(into: [String]()) { names, scalars in
            switch String(scalars) {
                case ".":
                    break
                case "..":
                    _ = names.popLast()
                case let name:
                    names.append(name)
            }
        }
    }
}
