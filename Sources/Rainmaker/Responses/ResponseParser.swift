// SPDX-FileCopyrightText: 2025 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
import os

///
/// Parse WebDAV XML responses to own types.
///
enum ResponseParser {
    ///
    /// Tells about items the server describes in an unusual way, which nothing else reveals because they are listed like all others.
    ///
    private static let logger = Logger(category: "ResponseParser")

    static func items(from data: Data, webDAVPathPrefix: String) throws -> [Item] {
        let root = try XMLTreeBuilder(data: data).parse()
        let responses = root.elements(forName: "d:response")

        return try responses.map { response in
            try parseItem(from: response, webDAVPathPrefix: webDAVPathPrefix)
        }
    }

    static func trashItems(from data: Data, trashbinPathPrefix: String) throws -> [TrashItem] {
        let root = try XMLTreeBuilder(data: data).parse()
        let responses = root.elements(forName: "d:response")

        return try responses.compactMap { response in
            try parseTrashItem(from: response, trashbinPathPrefix: trashbinPathPrefix)
        }
    }

    // MARK: - Private

    ///
    /// The path of a resource below `prefix`, before which the path of the server's own address may come.
    ///
    private static func path(of href: URL, below prefix: String) throws -> String {
        let path = href.compatibilityPath(percentEncoded: false)

        // Without a slash or the end after the prefix, it is the path of another account, such as `admin2` instead of `admin`.
        guard let range = path.range(of: prefix), [nil, "/"].contains(path[range.upperBound...].unicodeScalars.first) else {
            throw RainmakerError.responseDecodingFailed(reason: "href does not have expected prefix!")
        }

        return String(path[range.upperBound...])
    }

    private static func parseItem(from response: Element, webDAVPathPrefix: String) throws -> Item {
        guard let hrefString = response.firstElement(forName: "d:href")?.stringValue, let href = URL(string: hrefString) else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to get href.")
        }

        let path = try path(of: href, below: webDAVPathPrefix)

        let propstats = response.elements(forName: "d:propstat")

        guard let propstat = propstats.first(where: { candidate in
            candidate.firstElement(forName: "d:status")?.stringValue == "HTTP/1.1 200 OK"
        }) else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to find propstat element with status code 200 for: \(href.absoluteString)")
        }

        guard let prop = propstat.firstElement(forName: "d:prop") else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to find prop element for: \(href.absoluteString)")
        }

        // MARK: creation

        guard let creationString = prop.firstElement(forName: "nc:creation_time")?.stringValue, let creationTimeInterval = TimeInterval(creationString) else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to get creation time for: \(href.absoluteString)")
        }

        let creationDate = Date(timeIntervalSince1970: creationTimeInterval)

        // MARK: modification

        // The server leaves the date out when it is zero, as it is for external storage nobody opened yet.
        let lastModifiedString = prop.firstElement(forName: "d:getlastmodified")?.stringValue ?? "Thu, 01 Jan 1970 00:00:00 GMT"

        guard let modification = Date(httpDate: lastModifiedString) else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to parse last modified date: \(lastModifiedString)")
        }

        // MARK: entityTag

        guard let entityTag = prop.firstElement(forName: "d:getetag")?.stringValue else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to get entity tag for: \(href.absoluteString)")
        }

        // MARK: size

        guard let sizeString = prop.firstElement(forName: "oc:size")?.stringValue, let sizeValue = Int64(sizeString) else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to get size for: \(href.absoluteString)")
        }

        // The server reports a negative size for a directory it has not scanned yet.
        let size = UInt64(exactly: sizeValue)

        // MARK: displayName

        let displayName = prop.firstElement(forName: "d:displayname")?.stringValue

        // MARK: isDirectory

        let isDirectory = prop.firstElement(forName: "d:resourcetype")?.elements(forName: "d:collection").isEmpty == false

        // MARK: contentType

        let contentType: String?

        if isDirectory {
            contentType = nil
        } else {
            guard let type = prop.firstElement(forName: "d:getcontenttype")?.stringValue else {
                throw RainmakerError.responseDecodingFailed(reason: "Failed to get content type name for: \(href.absoluteString)")
            }

            contentType = type
        }

        // MARK: id

        guard let id = prop.firstElement(forName: "oc:id")?.stringValue else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to get id for: \(href.absoluteString)")
        }

        // MARK: fileId

        guard let fileId = (prop.firstElement(forName: "oc:fileid")?.stringValue).flatMap({ Int($0) }) else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to get file id for: \(href.absoluteString)")
        }

        // MARK: permissions

        // The element is empty for an item which grants nothing.
        guard let permissionsString = prop.firstElement(forName: "oc:permissions")?.text else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to get permissions for: \(href.absoluteString)")
        }

        let permissions = Permission.parse(permissionsString)

        // MARK: isEncrypted

        let isEncrypted = isDirectory && prop.firstElement(forName: "nc:is-encrypted")?.stringValue == "1"

        // MARK: isFavorite

        let isFavorite = prop.firstElement(forName: "oc:favorite")?.stringValue == "1"

        // MARK: isMountRoot

        let isMountRoot = prop.firstElement(forName: "nc:is-mount-root")?.stringValue == "true"

        // MARK: comments

        let commentsPath = prop.firstElement(forName: "oc:comments-href")?.stringValue

        let commentCount = UInt(prop.firstElement(forName: "oc:comments-count")?.stringValue ?? "") ?? 0
        let unreadCommentCount = UInt(prop.firstElement(forName: "oc:comments-unread")?.stringValue ?? "") ?? 0

        let comments = Item.Comments(path: commentsPath, count: commentCount, unread: unreadCommentCount)

        // MARK: quota

        var quota: Quota?

        if let usedBytesString = prop.firstElement(forName: "d:quota-used-bytes")?.stringValue,
           let availableBytesString = prop.firstElement(forName: "d:quota-available-bytes")?.stringValue
        {
            if let usedBytes = Int64(usedBytesString), let availableBytes = Int64(availableBytesString) {
                let available = AvailableQuota(availableBytes)
                quota = Quota(available: available, used: usedBytes)
            }
        }

        // MARK: owner

        let ownerId = prop.firstElement(forName: "oc:owner-id")?.stringValue
        let ownerDisplayName = prop.firstElement(forName: "oc:owner-display-name")?.stringValue
        let owner = ownerId.map { User(id: $0, displayName: ownerDisplayName ?? $0) }

        // MARK: hasPreview

        let hasPreview = prop.firstElement(forName: "nc:has-preview")?.stringValue == "true"

        // MARK: isHidden

        let isHidden = prop.firstElement(forName: "nc:hidden")?.stringValue == "true"

        // MARK: upload

        let upload: Date?

        if isDirectory {
            upload = nil
        } else {
            guard let uploadString = prop.firstElement(forName: "nc:upload_time")?.stringValue else {
                throw RainmakerError.responseDecodingFailed(reason: "Failed to get upload time for: \(href.absoluteString)")
            }

            upload = Date(timeIntervalSince1970: TimeInterval(uploadString) ?? 0)
        }

        // MARK: lock

        let lock = parseLock(from: prop, fileId: fileId)

        if size == nil || displayName == nil || ownerDisplayName == nil || permissionsString.isEmpty || permissions.count < permissionsString.count {
            logger.debug("Unusual item \(fileId) with size \(sizeValue), permissions \"\(permissionsString, privacy: .public)\", display name \"\(displayName ?? "")\", owner \"\(ownerId ?? "")\" and owner display name \"\(ownerDisplayName ?? "")\"")
        }

        return Item(
            comments: comments,
            contentType: contentType,
            creation: creationDate,
            entityTag: entityTag,
            fileId: fileId,
            hasPreview: hasPreview,
            href: href,
            id: id,
            isDirectory: isDirectory,
            isEncrypted: isEncrypted,
            isFavorite: isFavorite,
            isHidden: isHidden,
            isMountRoot: isMountRoot,
            lock: lock,
            modification: modification,
            name: displayName ?? href.lastPathComponent,
            quota: quota,
            owner: owner,
            path: path,
            permissions: permissions,
            size: size,
            upload: upload
        )
    }

    ///
    /// Read the lock of an item, or `nil` when it is not locked or when the server leaves out the kind of the lock or its time.
    ///
    /// The server names an owner for the locks of users and clients only, and an editor for the locks of apps only.
    /// Of a lock on another server it knows neither, only a display name.
    ///
    private static func parseLock(from prop: Element, fileId: Int) -> Lock? {
        guard prop.firstElement(forName: "nc:lock")?.stringValue == "1" else {
            return nil
        }

        guard let time = (prop.firstElement(forName: "nc:lock-time")?.stringValue).flatMap(TimeInterval.init) else {
            return nil
        }

        // A lock without a lifetime or with one of zero or less never ends by itself.
        let lifetime = (prop.firstElement(forName: "nc:lock-timeout")?.stringValue).flatMap(TimeInterval.init) ?? 0
        let creation = Date(timeIntervalSince1970: time)
        let timeOut = lifetime > 0 ? creation.addingTimeInterval(lifetime) : nil
        let displayName = prop.firstElement(forName: "nc:lock-owner-displayname")?.stringValue
        let ownerId = prop.firstElement(forName: "nc:lock-owner")?.stringValue ?? ""
        let owner = User(id: ownerId, displayName: displayName ?? ownerId)
        let editor = prop.firstElement(forName: "nc:lock-owner-editor")?.stringValue

        if ownerId.isEmpty, editor == nil {
            logger.debug("Unusual item \(fileId) with a lock which names neither a user nor an app")
        }

        switch prop.firstElement(forName: "nc:lock-owner-type")?.stringValue {
            case "0":
                return .user(owner: owner, time: creation, timeOut: timeOut)
            case "1":
                return .app(editor: editor, name: displayName, time: creation, timeOut: timeOut)
            case "2":
                return .token(owner: owner, time: creation, timeOut: timeOut)
            default:
                return nil
        }
    }

    private static func parseTrashItem(from response: Element, trashbinPathPrefix: String) throws -> TrashItem? {
        guard let hrefString = response.firstElement(forName: "d:href")?.stringValue, let href = URL(string: hrefString) else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to get href.")
        }

        let path = try path(of: href, below: trashbinPathPrefix)

        // The trash bin root itself is part of the listing. It carries no trash metadata and is skipped.
        if path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).isEmpty {
            return nil
        }

        let propstats = response.elements(forName: "d:propstat")

        guard let propstat = propstats.first(where: { candidate in
            candidate.firstElement(forName: "d:status")?.stringValue == "HTTP/1.1 200 OK"
        }) else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to find propstat element with status code 200 for: \(href.absoluteString)")
        }

        guard let prop = propstat.firstElement(forName: "d:prop") else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to find prop element for: \(href.absoluteString)")
        }

        // MARK: name

        // Without a trash file name this response does not describe a trashed item (e.g. the trash bin root) and is skipped.
        guard let name = prop.firstElement(forName: "nc:trashbin-filename")?.stringValue else {
            return nil
        }

        // MARK: originalLocation

        guard let originalLocation = prop.firstElement(forName: "nc:trashbin-original-location")?.stringValue else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to get original location for: \(href.absoluteString)")
        }

        // MARK: deletion

        guard let deletionString = prop.firstElement(forName: "nc:trashbin-deletion-time")?.stringValue, let deletionInterval = TimeInterval(deletionString) else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to get deletion time for: \(href.absoluteString)")
        }

        let deletion = Date(timeIntervalSince1970: deletionInterval)

        // MARK: isDirectory

        let isDirectory = prop.firstElement(forName: "d:resourcetype")?.elements(forName: "d:collection").isEmpty == false

        // MARK: size

        let size = (prop.firstElement(forName: "oc:size")?.stringValue).flatMap { UInt64($0) } ?? (prop.firstElement(forName: "d:getcontentlength")?.stringValue).flatMap { UInt64($0) }

        return TrashItem(
            id: href.lastPathComponent,
            path: path,
            href: href,
            name: name,
            originalLocation: originalLocation,
            deletion: deletion,
            isDirectory: isDirectory,
            size: size
        )
    }
}
