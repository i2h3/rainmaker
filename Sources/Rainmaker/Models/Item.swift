// SPDX-FileCopyrightText: 2025 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// Represents a file system item, directories and files alike.
///
public struct Item: Model, Hashable, Identifiable, CustomStringConvertible, CustomDebugStringConvertible {
    ///
    /// Information about comments related to an Item.
    ///
    public struct Comments: Model, Hashable {
        ///
        /// The path of the comments on the server, e.g. `"/remote.php/dav/comments/files/42"`, or `nil` when the server does not tell it.
        ///
        public let path: String?

        ///
        /// The number of comments in total.
        ///
        public let count: UInt

        ///
        /// The number of unread comments.
        ///
        public let unread: UInt
    }

    ///
    /// Structured information about related comments.
    ///
    public let comments: Comments

    ///
    /// The MIME type of the item.
    ///
    /// This is available for files only. For directories, this is always `nil`.
    ///
    public let contentType: String?

    ///
    /// Creation date, which is the start of 1970 when the server does not know it, such as for a file uploaded with this library.
    ///
    public let creation: Date

    ///
    /// Opaque identifier for a particular version and state of the item.
    ///
    public let entityTag: String

    ///
    /// The number which identifies the item on the server it is located on.
    ///
    /// It is the same number as in ``ServerEvent/files(ids:)``, ``ActivityPreview/fileId`` and ``AssistantUpload/fileId``, while ``id`` also holds the identifier of the server.
    ///
    public let fileId: Int

    ///
    /// Whether a preview for the item is available or not.
    ///
    public let hasPreview: Bool

    ///
    /// The full path of the item on the server.
    ///
    public let href: URL

    ///
    /// The globally unique file identifier namespaced by the server identifier.
    ///
    public let id: String

    ///
    /// Whether the item is a directory or file.
    ///
    public let isDirectory: Bool

    ///
    /// Whether the item is an end-to-end encrypted folder.
    ///
    /// It is always `false` for a file, which is encrypted when one of the folders it lies in is, and for every item on a server without the end-to-end encryption app.
    /// The server refuses to list such a folder and to change anything in it, because this library does not support the encryption. ``Server`` then throws ``RainmakerError/unexpectedStatus(code:)`` with `403`. This also ends the recursive listing and the transfer of a folder which contains one.
    ///
    public let isEncrypted: Bool

    ///
    /// Whether this item is a favorite or not.
    ///
    public let isFavorite: Bool

    ///
    /// Whether the item should be hidden from the user or not.
    ///
    public let isHidden: Bool

    ///
    /// Whether the item is a mount root or not.
    /// For example, shared folders are mount roots.
    ///
    public let isMountRoot: Bool

    ///
    /// The lock on this item, or `nil` when it is not locked or when this library cannot read what the server tells about the lock, such as one of a kind it does not know.
    ///
    public let lock: Lock?

    ///
    /// Latest modification date, which is the start of 1970 when the server does not know it, such as for external storage nobody opened before.
    ///
    public let modification: Date

    ///
    /// The name the server displays for the item, which for the root directory is the identifier of the account, or the end of its path when the server does not send any.
    ///
    /// Take the last component of ``path`` for the name of a local file instead, because nothing keeps a server from sending a name here which leads out of a directory.
    ///
    public let name: String

    ///
    /// Directories come with quota usage information whereas this property is `nil` for files.
    ///
    public let quota: Quota?

    ///
    /// The owner of this item, or `nil` when the server does not name any.
    ///
    public let owner: User?

    ///
    /// The remote path of the item relative to the user's root directory, with a leading slash, e.g. `"/Documents/Example.md"`, and for a directory with a trailing one as well, e.g. `"/Documents/"`.
    ///
    public let path: String

    ///
    /// What the account may do with the item, and whether the item is shared with the account or mounted.
    ///
    /// This is empty when the server grants nothing, and leaves out what this library does not know.
    ///
    public let permissions: Set<Permission>

    ///
    /// The size of the item in bytes, or `nil` for a directory whose size the server does not know yet, such as external storage nobody opened before.
    ///
    /// In case of a directory, this is the total size of all content.
    ///
    public let size: UInt64?

    ///
    /// Time of upload.
    ///
    /// This is `nil` for directories.
    ///
    public let upload: Date?

    // MARK: - CustomStringConvertible

    ///
    /// Implementation for `CustomStringConvertible` conformance to have a concise and human-readable textual representation of an item.
    ///
    public var description: String {
        name
    }

    // MARK: - CustomDebugStringConvertible

    ///
    /// Implementation for `CustomDebugStringConvertible` conformance to have a concise and human-readable textual representation of an item.
    ///
    public var debugDescription: String {
        path
    }

    // MARK: - Encodable

    enum CodingKeys: CodingKey {
        case comments
        case contentType
        case creation
        case entityTag
        case fileId
        case hasPreview
        case href
        case id
        case isDirectory
        case isEncrypted
        case isFavorite
        case isHidden
        case isMountRoot
        case lock
        case modification
        case name
        case quota
        case owner
        case path
        case permissions
        case size
        case upload
    }

    ///
    /// Custom encoding implementation.
    ///
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(comments, forKey: .comments)
        try container.encodeIfPresent(contentType, forKey: .contentType)
        try container.encode(creation, forKey: .creation)
        try container.encode(entityTag, forKey: .entityTag)
        try container.encode(fileId, forKey: .fileId)
        try container.encode(hasPreview, forKey: .hasPreview)
        try container.encode(href, forKey: .href)
        try container.encode(id, forKey: .id)
        try container.encode(isDirectory, forKey: .isDirectory)
        try container.encode(isEncrypted, forKey: .isEncrypted)
        try container.encode(isFavorite, forKey: .isFavorite)
        try container.encode(isHidden, forKey: .isHidden)
        try container.encode(isMountRoot, forKey: .isMountRoot)
        try container.encodeIfPresent(lock, forKey: .lock)
        try container.encode(modification, forKey: .modification)
        try container.encode(name, forKey: .name)

        if isDirectory {
            try container.encode(quota, forKey: .quota)
        }

        try container.encodeIfPresent(owner, forKey: .owner)
        try container.encode(path, forKey: .path)

        let joinedPermissions = permissions.map(\.description).sorted()
        try container.encode(joinedPermissions, forKey: .permissions)

        try container.encodeIfPresent(size, forKey: .size)
        try container.encodeIfPresent(upload, forKey: .upload)
    }
}
