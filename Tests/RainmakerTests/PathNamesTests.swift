// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// About how `String.pathNames` cuts a path into the names ``Server`` matches local and remote items by.
///
@Suite("Path Names") struct PathNamesTests {
    @Test("Needless slashes and dots are resolved", arguments: [("", []), ("/", []), ("/Foo/Bar/", ["Foo", "Bar"]), ("Foo//Bar", ["Foo", "Bar"]), ("./Foo/Bar", ["Foo", "Bar"]), ("Foo/Baz/../Bar", ["Foo", "Bar"]), ("../../Foo", ["Foo"]), ("/.hidden/..more", [".hidden", "..more"])])
    func resolution(path: String, names: [String]) {
        #expect(path.pathNames == names)
    }

    @Test("A slash counts next to a character which would merge with it", arguments: ["\u{301}a", "\u{FE0F}a", "\u{200D}a", "\u{93E}a", "a\u{600}"])
    func merging(name: String) {
        #expect("/Foo/\(name)/\(name)".pathNames.map { Array($0.unicodeScalars) } == ["Foo", name, name].map { Array($0.unicodeScalars) })
    }
}
