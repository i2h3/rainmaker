// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// The server's rules for the names of files and directories, with which a client can check a name before it sends anything.
///
/// A server refuses names such as `.htaccess` and those ending in `.part`, and when its administrator wants all names to work on Windows also those such as `con.txt` and `What?`.
/// ``Server/createDirectory(_:)``, ``Server/upload(_:to:force:chunkSize:)`` and ``Server/move(_:to:overwrite:)`` send every name as it is, and for a refused one they throw an error which does not tell the reason: mostly ``RainmakerError/unexpectedStatus(code:)`` with `400`, but for one ending in `.part` in lower case, which the server takes for an existing file, for example ``RainmakerError/fileAlreadyExists(_:)`` or ``RainmakerError/responseDecodingFailed(reason:)``. ``violation(for:)`` tells it.
///
/// The server advertises the rules inside the `files` capability object, which is why ``key`` is `"files"`, as it is for ``ChunkedUpload`` and ``Trashing``. Before Nextcloud 35, only authenticated clients receive this object.
/// The rules are those from the moment the capabilities were requested, and an administrator can change them at any time.
///
/// The server has the last word, because it also refuses names which break none of these rules:
///
/// - Names with characters outside the Basic Multilingual Plane, such as most emoji, when its database cannot store them.
/// - Names which an app such as File access control does not allow.
/// - Every name below a directory whose own name breaks a rule. When that rule is a forbidden extension which begins with a dot, such as `.filepart` but not `.part`, a client can still create and upload something there, but not move something there.
///
public struct FileNaming: Capability {
    ///
    /// The name of the object the server advertises this capability under, which is the shared `files` object rather than one of its own.
    ///
    public static let key = "files"

    ///
    /// The names no file or directory may have, in lower case, e.g. `".htaccess"`.
    ///
    /// This corresponds to the Nextcloud `files.forbidden_filenames` capability. An empty list means that there is no such rule.
    ///
    public let forbiddenNames: [String]

    ///
    /// What no name may consist of before its first dot, in lower case, e.g. `"con"`, which also forbids `con.txt`.
    ///
    /// This corresponds to the Nextcloud `files.forbidden_filename_basenames` capability. An empty list means that there is no such rule.
    ///
    public let forbiddenBasenames: [String]

    ///
    /// The characters no name may contain, which always include the backslash and the slash.
    ///
    /// This corresponds to the Nextcloud `files.forbidden_filename_characters` capability. Control characters are always forbidden as well, whether they are listed or not.
    ///
    public let forbiddenCharacters: [String]

    ///
    /// What no name may end with, in lower case, which always includes `".part"`.
    ///
    /// This corresponds to the Nextcloud `files.forbidden_filename_extensions` capability. An entry does not have to begin with a dot, e.g. `" "` where names have to work on Windows.
    ///
    public let forbiddenExtensions: [String]

    ///
    /// Whether the rules contain everything Windows does not allow in names, or `nil` when the server does not tell it, which is before Nextcloud 32 and to clients without credentials.
    ///
    /// This corresponds to the Nextcloud `files.windows_compatible_filenames` capability. ``violation(for:)`` does not need it, because the lists contain these rules already.
    ///
    public let isWindowsCompatible: Bool?

    ///
    /// The keys this capability is decoded from, which are the names the server sends.
    ///
    private enum CodingKeys: String, CodingKey {
        case forbiddenNames = "forbidden_filenames"
        case forbiddenBasenames = "forbidden_filename_basenames"
        case forbiddenCharacters = "forbidden_filename_characters"
        case forbiddenExtensions = "forbidden_filename_extensions"
        case isWindowsCompatible = "windows_compatible_filenames"
    }

    ///
    /// Create the rules from their parts, for example to fake them in a test or a preview.
    ///
    /// - Parameters:
    ///     - forbiddenNames: The names no file or directory may have.
    ///     - forbiddenBasenames: What no name may consist of before its first dot.
    ///     - forbiddenCharacters: The characters no name may contain.
    ///     - forbiddenExtensions: What no name may end with.
    ///     - isWindowsCompatible: Whether the rules contain everything Windows does not allow in names.
    ///
    public init(forbiddenNames: [String] = [], forbiddenBasenames: [String] = [], forbiddenCharacters: [String] = [], forbiddenExtensions: [String] = [], isWindowsCompatible: Bool? = nil) {
        self.forbiddenNames = forbiddenNames
        self.forbiddenBasenames = forbiddenBasenames
        self.forbiddenCharacters = forbiddenCharacters
        self.forbiddenExtensions = forbiddenExtensions
        self.isWindowsCompatible = isWindowsCompatible
    }

    ///
    /// Decode the capability, taking a list the server does not send for an empty one.
    ///
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        forbiddenNames = try container.decodeIfPresent([String].self, forKey: .forbiddenNames) ?? []
        forbiddenBasenames = try container.decodeIfPresent([String].self, forKey: .forbiddenBasenames) ?? []
        forbiddenCharacters = try container.decodeIfPresent([String].self, forKey: .forbiddenCharacters) ?? []
        forbiddenExtensions = try container.decodeIfPresent([String].self, forKey: .forbiddenExtensions) ?? []
        isWindowsCompatible = try container.decodeIfPresent(Bool.self, forKey: .isWindowsCompatible)
    }

    ///
    /// Find the first rule of the server a name breaks.
    ///
    /// The rules are checked in the order of the cases of ``FileNameViolation``, as the server does it.
    /// Upper and lower case make no difference, except for ``forbiddenCharacters``. The same letter in different Unicode forms does make one, because the server compares the bytes of a name, but it also looks for the composed form of the name in ``forbiddenNames``.
    ///
    /// - Parameters:
    ///     - name: The name of a single file or directory. In a path, the slash would break a rule.
    ///
    /// - Returns: The rule the name breaks, or `nil` when it breaks none. The server can still refuse the name for one of the reasons ``FileNaming`` lists.
    ///
    public func violation(for name: String) -> FileNameViolation? {
        // These are the characters the server trims, which are fewer than those Foundation takes for white space.
        let trimmed = name.trimmingCharacters(in: CharacterSet(charactersIn: " \t\n\r\0\u{B}"))

        if trimmed.isEmpty {
            return .empty
        }

        if trimmed == "." || trimmed == ".." {
            return .reservedDirectoryName
        }

        // From here on, the name is compared as bytes, because `String` takes different Unicode forms of the same letter for equal.
        let bytes = Data(name.utf8)
        let lowercased = Data(name.lowercased().utf8)

        if bytes.count > 250 {
            return .tooLong
        }

        // The server looks for these names a second time after it composed the letters.
        let composed = Data(name.precomposedStringWithCanonicalMapping.lowercased().utf8)

        if let entry = forbiddenNames.first(where: { [lowercased, composed].contains(Data($0.lowercased().utf8)) }) {
            return .forbiddenName(entry)
        }

        // A dot at the start belongs to the part before the first dot.
        let basename = lowercased.prefix(upTo: lowercased.dropFirst().firstIndex(of: UInt8(ascii: ".")) ?? lowercased.endIndex)

        if let entry = forbiddenBasenames.first(where: { basename == Data($0.lowercased().utf8) }) {
            return .forbiddenBasename(entry)
        }

        if let entry = forbiddenExtensions.first(where: { lowercased.suffix($0.lowercased().utf8.count) == Data($0.lowercased().utf8) }) {
            return .forbiddenExtension(entry)
        }

        if bytes.contains(where: { $0 < 32 }) {
            return .controlCharacter
        }

        if let entry = forbiddenCharacters.first(where: { $0.isEmpty || bytes.range(of: Data($0.utf8)) != nil }) {
            return .forbiddenCharacter(entry)
        }

        return nil
    }
}
