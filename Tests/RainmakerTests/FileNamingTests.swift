// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
import Rainmaker
import Testing

///
/// About ``FileNaming/violation(for:)`` and the decoding of the rules it checks, without a server, because both are pure.
///
/// ``FileNameRejectionTests`` proves against live servers that they refuse what is found here.
///
@Suite("File Naming") struct FileNamingTests {
    ///
    /// The rules of a server as it comes.
    ///
    private let ordinary = FileNaming(forbiddenNames: [".htaccess"], forbiddenCharacters: ["\\", "/"], forbiddenExtensions: [".filepart", ".part"])

    ///
    /// The rules of a server whose names have to work on Windows, reduced to some of the many forbidden basenames.
    ///
    private let windows = FileNaming(forbiddenNames: [".htaccess"], forbiddenBasenames: ["con", "aux", "nul", "com1", "lpt¹"], forbiddenCharacters: ["\\", "/", "<", ">", ":", "\"", "|", "?", "*"], forbiddenExtensions: [" ", ".", ".filepart", ".part"])

    @Test("Decodes Missing Rules As None")
    func decodesNothing() throws {
        let naming = try JSONDecoder().decode(FileNaming.self, from: Data("{}".utf8))
        #expect(naming.forbiddenNames.isEmpty)
        #expect(naming.forbiddenBasenames.isEmpty)
        #expect(naming.forbiddenCharacters.isEmpty)
        #expect(naming.forbiddenExtensions.isEmpty)
        #expect(naming.isWindowsCompatible == nil)
    }

    @Test("Decodes The Rules As Sent")
    func decodesRules() throws {
        let naming = try JSONDecoder().decode(FileNaming.self, from: Data(#"{"windows_compatible_filenames":true,"forbidden_filename_basenames":["nul","CON","aux"]}"#.utf8))
        #expect(naming.isWindowsCompatible == true)
        #expect(naming.forbiddenBasenames == ["nul", "CON", "aux"])
    }

    @Test("Ordinary Rules", arguments: [
        ("", .empty),
        ("   ", .empty),
        (" \t\n", .empty),
        ("\u{0}\u{B}\r\n", .empty),
        (".", .reservedDirectoryName),
        ("..", .reservedDirectoryName),
        (" .. ", .reservedDirectoryName),
        ("...", nil),
        ("\u{A0}", nil),
        ("\u{C}", .controlCharacter),
        (String(repeating: "a", count: 250), nil),
        (String(repeating: "a", count: 251), .tooLong),
        (" " + String(repeating: "a", count: 250), .tooLong),
        (String(repeating: "\u{E9}", count: 125), nil),
        (String(repeating: "\u{E9}", count: 126), .tooLong),
        (".htaccess", .forbiddenName(".htaccess")),
        (".HTAccess", .forbiddenName(".htaccess")),
        ("x.htaccess", nil),
        ("Report.part", .forbiddenExtension(".part")),
        ("REPORT.PART", .forbiddenExtension(".part")),
        (".part", .forbiddenExtension(".part")),
        ("part", nil),
        ("Draft.filepart", .forbiddenExtension(".filepart")),
        ("Report.part.txt", nil),
        ("a\\b", .forbiddenCharacter("\\")),
        ("a/b", .forbiddenCharacter("/")),
        ("a\u{0}b", .controlCharacter),
        ("a\u{1F}b", .controlCharacter),
        ("a\u{7F}b", nil),
        ("a\u{85}b", nil),
        ("\u{1}.part", .forbiddenExtension(".part")),
        ("Note ", nil),
        ("Readme.md", nil),
    ] as [(String, FileNameViolation?)])
    func ordinaryRules(name: String, expected: FileNameViolation?) {
        #expect(ordinary.violation(for: name) == expected)
    }

    @Test("Windows Rules", arguments: [
        ("CON", .forbiddenBasename("con")),
        ("con.txt", .forbiddenBasename("con")),
        ("Con.tar.gz", .forbiddenBasename("con")),
        (".con", nil),
        ("conference.txt", nil),
        ("LPT¹.log", .forbiddenBasename("lpt¹")),
        ("Note ", .forbiddenExtension(" ")),
        ("Note.", .forbiddenExtension(".")),
        ("Report.part", .forbiddenExtension(".part")),
        ("a<b", .forbiddenCharacter("<")),
        ("What?", .forbiddenCharacter("?")),
    ] as [(String, FileNameViolation?)])
    func windowsRules(name: String, expected: FileNameViolation?) {
        #expect(windows.violation(for: name) == expected)
    }

    @Test("Compares Bytes Rather Than Letters", arguments: [
        (FileNaming(forbiddenNames: ["caf\u{E9}"]), "Caf\u{E9}", .forbiddenName("caf\u{E9}")),
        (FileNaming(forbiddenNames: ["caf\u{E9}"]), "Cafe\u{301}", .forbiddenName("caf\u{E9}")),
        (FileNaming(forbiddenNames: ["cafe\u{301}"]), "Caf\u{E9}", nil),
        (FileNaming(forbiddenBasenames: ["caf\u{E9}"]), "Cafe\u{301}.txt", nil),
        (FileNaming(forbiddenExtensions: ["\u{E9}"]), "Cafe\u{301}", nil),
        (FileNaming(forbiddenCharacters: ["\u{E9}"]), "Cafe\u{301}", nil),
        (FileNaming(forbiddenCharacters: ["\u{301}"]), "Cafe\u{301}", .forbiddenCharacter("\u{301}")),
        (FileNaming(forbiddenCharacters: ["A"]), "a", nil),
        (FileNaming(forbiddenCharacters: ["ab"]), "cab", .forbiddenCharacter("ab")),
        (FileNaming(forbiddenNames: [".HTAccess"]), ".htaccess", .forbiddenName(".HTAccess")),
    ] as [(FileNaming, String, FileNameViolation?)])
    func comparison(naming: FileNaming, name: String, expected: FileNameViolation?) {
        // The description is compared scalar by scalar, because the violations themselves compare their entries by canonical equivalence.
        #expect(Array(String(describing: naming.violation(for: name)).unicodeScalars) == Array(String(describing: expected).unicodeScalars))
    }

    @Test("Finds The Rule The Server Checks First", arguments: [
        (String(repeating: " ", count: 251), .empty),
        (String(repeating: "a", count: 250) + ".part", .tooLong),
        ("con", .forbiddenName("con")),
        ("con.part", .forbiddenBasename("con")),
        (".con.part", .forbiddenBasename(".con")),
        ("a<\u{1}.part", .forbiddenExtension(".part")),
        ("a<\u{1}", .controlCharacter),
    ] as [(String, FileNameViolation)])
    func order(name: String, expected: FileNameViolation) {
        let naming = FileNaming(forbiddenNames: ["con"], forbiddenBasenames: ["con", ".con"], forbiddenCharacters: ["<"], forbiddenExtensions: [".part"])

        #expect(naming.violation(for: name) == expected)
    }

    @Test("Empty Entries Match Every Name", arguments: [
        (FileNaming(forbiddenExtensions: [""]), .forbiddenExtension("")),
        (FileNaming(forbiddenCharacters: [""]), .forbiddenCharacter("")),
    ] as [(FileNaming, FileNameViolation)])
    func emptyEntries(naming: FileNaming, expected: FileNameViolation) {
        #expect(naming.violation(for: "Readme.md") == expected)
    }
}
