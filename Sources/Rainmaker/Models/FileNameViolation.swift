// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

///
/// The rule of a server which the name of a file or directory breaks, as ``FileNaming/violation(for:)`` finds it.
///
/// The cases are in the order in which the server checks its rules. An associated value is the entry of the list in ``FileNaming`` which the name matches, exactly as it stands there.
///
/// The enum is marked as nonexhaustive, so a later minor version can add cases, and a switch in another package needs `@unknown default`.
///
@nonexhaustive
public enum FileNameViolation: Equatable, Sendable {
    ///
    /// The name is empty or consists of white space only.
    ///
    case empty

    ///
    /// The name is `.` or `..`, also with white space around it, which stand for the directory itself and the one above.
    ///
    case reservedDirectoryName

    ///
    /// The name is longer than 250 bytes in UTF-8.
    ///
    case tooLong

    ///
    /// Nothing may have this name, which is one of ``FileNaming/forbiddenNames``.
    ///
    case forbiddenName(String)

    ///
    /// The part of the name before its first dot is one of ``FileNaming/forbiddenBasenames``.
    ///
    case forbiddenBasename(String)

    ///
    /// The name ends with one of ``FileNaming/forbiddenExtensions``.
    ///
    case forbiddenExtension(String)

    ///
    /// The name contains a control character, which is one from U+0000 to U+001F, such as a line break.
    ///
    case controlCharacter

    ///
    /// The name contains one of ``FileNaming/forbiddenCharacters``.
    ///
    case forbiddenCharacter(String)
}
