// SPDX-FileCopyrightText: 2025 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
import os

///
/// Main type to interact with an account on a Nextcloud server.
///
/// It needs the address of the server and, for most features, the credentials of an account, which should be an app password rather than the password of the account:
///
/// ```swift
/// let server = Server(address: URL(string: "https://cloud.example.com")!, password: "app password", user: "alice")
/// let items: [Item] = try await server.enumerate(at: "/", recursively: false)
/// ```
///
/// A ``Server`` keeps no state between calls, so tasks can share one.
/// The articles about the features, which <doc:Rainmaker> lists, group the methods and explain how they belong together.
///
public final class Server: Sendable {
    static let resourceURL = Bundle.module.resourceURL!

    ///
    /// The range of page sizes the activity endpoint accepts.
    ///
    /// The server silently reduces anything larger to two hundred and answers with an internal error rather than with a validation error for a page size of zero or below, so ``activities(filter:since:limit:sort:previews:objectType:objectId:)`` clamps to this range before sending the request. Clamping rather than passing the value through keeps the requested page size and the honored one the same.
    ///
    static let activityLimits = 1 ... 200

    ///
    /// The path of the notes app's REST API relative to ``appsAddress``, which every notes endpoint except those for attachments is resolved against.
    ///
    /// The `v1` segment selects the major version of the API, while the minor version the installed app serves is only learned from the `X-Notes-API-Versions` header of each response and checked against ``Notes/minimumAPIVersion``.
    /// Endpoints for attachments are resolved against ``notesAttachmentAPIRoot`` instead.
    ///
    static let notesAPIRoot = "notes/api/v1/"

    ///
    /// The path of the notes app's attachment endpoints relative to ``appsAddress``, which differs from ``notesAPIRoot`` in naming the minor version as well.
    ///
    /// Releases of the notes app before 6.1 route their attachment endpoints only below the `v1.4` segment and answer the same paths below `v1` with an error, while every release advertising API version 1.4 accepts this one.
    ///
    static let notesAttachmentAPIRoot = "notes/api/v1.4/"

    ///
    /// The chunk size ``upload(_:to:force:chunkSize:)`` uses when the caller does not choose one, which is 10 MiB.
    ///
    /// This keeps a single request well below what reverse proxies commonly cap request bodies at, see ``ChunkedUpload/maxSize``, while a file of many gigabytes still fits into the ten thousand chunks a transfer may consist of.
    ///
    public static let defaultChunkSize = 10 * 1024 * 1024

    ///
    /// The smallest chunk size ``upload(_:to:force:chunkSize:)`` sends, which is 5 MiB.
    ///
    /// A server keeping its files in an S3 compatible object storage assembles the chunks as a multipart upload, and S3 rejects every part but the last below this size. Such a server reports that only when the transfer is finalized, after every chunk has already been sent, so a smaller requested chunk size is raised to this one before anything is sent rather than being passed through.
    ///
    public static let minimumChunkSize = 5 * 1024 * 1024

    ///
    /// The number of chunks a single transfer may consist of at most, which the server limits to ten thousand.
    ///
    /// ``effectiveChunkSize(for:requested:)`` raises the chunk size as far as needed for a file to fit into this many chunks.
    ///
    static let maximumChunkCount: Int64 = 10000

    ///
    /// The number of bytes copied at once while a chunk is staged into a temporary file, which is 1 MiB.
    ///
    /// Staging copies through a buffer of this size rather than reading a whole chunk into memory, so the memory a chunked upload needs does not grow with the chunk size.
    ///
    static let stagingBufferSize = 1024 * 1024

    nonisolated(unsafe) let fileManager = FileManager.default
    let logger = Logger(category: "Server")

    ///
    /// The decoder every JSON response body is read with, shared across calls rather than created per endpoint.
    ///
    /// It is configured once in ``init(address:password:user:userId:session:webSocket:userAgent:)`` and never changed afterwards, which is what keeps it safe to share across concurrent calls.
    /// Its counterpart for request bodies is ``jsonEncoder``.
    ///
    let jsonDecoder: JSONDecoder

    ///
    /// The encoder every JSON request body is written with, the counterpart of ``jsonDecoder`` for what is sent rather than what is received.
    ///
    /// It is configured once in ``init(address:password:user:userId:session:webSocket:userAgent:)`` and never changed afterwards, for the same reason as ``jsonDecoder``.
    /// The notes app is the first API this library sends JSON to, and the request bodies for it encode their dates themselves in the form that app expects, so the date strategy set here only keeps both directions consistent for whatever does not.
    ///
    let jsonEncoder: JSONEncoder

    let session: any Requesting

    ///
    /// Opens the `notify_push` WebSocket for ``events(_:)``, through which ``ServerEventCoordinator`` hands it to each ``PushNotificationsConnection``.
    ///
    /// It is never used with the ``ServerEventTransport/polling`` transport or on watchOS, where ``ServerEventCoordinator/platformSupportsWebSocket`` is `false`.
    ///
    let webSocket: any WebSocketConnecting

    ///
    /// The address of the Nextcloud server, including the path of one which is installed in a subfolder, e.g. `https://example.com/nextcloud`.
    ///
    public let address: URL

    ///
    /// In most cases, this is the app password and not the account password.
    ///
    public let password: String?

    ///
    /// The Nextcloud login name used to identify as, together with ``password``.
    ///
    /// A server can accept an email address or a login attribute of an LDAP directory as the login name, which then differs from the identifier of the account in ``userId``.
    ///
    public let user: String?

    ///
    /// The identifier the server keys the account by, as ``currentUser()`` returns it in ``User/id``.
    ///
    /// The WebDAV addresses of the account, such as ``webDAVAddress``, are built from it.
    /// When it is `nil`, ``user`` takes its place in them, which is only reliable for accounts whose login name is their identifier.
    ///
    public let userId: String?

    ///
    /// The user agent to report as in HTTP request headers.
    ///
    public let userAgent: String

    ///
    /// The path prefix appended to the base address before the actual remote subject path on every WebDAV request, including the identifier of the account.
    ///
    /// Looks like `"/remote.php/dav/files/<userId>"`.
    ///
    let webDAVPathPrefix: String

    ///
    /// WebDAV root address for the account on the server, which names the account by ``userId``.
    ///
    public let webDAVAddress: URL

    ///
    /// Root address of the server's OCS API.
    ///
    /// Looks like `"/ocs/v2.php/"` and is what ``makeOCSRequest(for:method:queryItems:)`` resolves its path against.
    ///
    public let OCSAddress: URL

    ///
    /// Root address of the server apps' own REST APIs, which are reachable outside the OCS root.
    ///
    /// Looks like `"/index.php/apps/"` and is what ``makeAppRequest(for:method:queryItems:)`` resolves its path against.
    ///
    public let appsAddress: URL

    ///
    /// The path prefix appended to the base address before the actual remote subject path on every trash bin WebDAV request, including the identifier of the account.
    ///
    /// Looks like `"/remote.php/dav/trashbin/<userId>/trash"`.
    ///
    let trashbinPathPrefix: String

    ///
    /// WebDAV address of the user's trash bin on the server.
    ///
    public let trashbinAddress: URL

    ///
    /// WebDAV address of the user's restore collection, used as the destination when restoring a trashed item.
    ///
    /// Looks like `"/remote.php/dav/trashbin/<userId>/restore"`.
    ///
    public let trashbinRestoreAddress: URL

    ///
    /// WebDAV address of the user's upload collection, below which ``upload(_:to:force:chunkSize:)`` stages the chunks of a large file until the server assembles them.
    ///
    /// Looks like `"/remote.php/dav/uploads/<userId>"`.
    ///
    public let uploadsAddress: URL

    // MARK: - Helpers

    ///
    /// Helper method which ensures this object was set up with a user name and password.
    ///
    /// It is internal rather than private because the extensions of ``Server`` in other files, such as the notes features in `Server+Notes.swift`, guard their calls with it as well.
    ///
    /// - Throws: If this is called and the ``user`` or ``password`` are not defined.
    ///
    func requireCredentials() throws {
        guard user != nil, password != nil else {
            throw RainmakerError.credentialsRequired
        }
    }

    ///
    /// Decode the JSON body of a response, describing what was expected in the ``RainmakerError/responseDecodingFailed(reason:)`` thrown when something else came, such as the page of a server which is not Nextcloud.
    ///
    func decodePayload<Payload: Decodable>(_: Payload.Type, from data: Data, describing expectation: String) throws -> Payload {
        do {
            return try jsonDecoder.decode(Payload.self, from: data)
        } catch {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not answer with \(expectation): \(error)")
        }
    }

    ///
    /// Map the status of a response to one of the Talk app's chat endpoints onto ``RainmakerError``, which is what ``messages(ofConversation:limit:)``, ``sendMessage(_:toConversation:)`` and ``sendFile(_:toConversation:caption:)`` share.
    ///
    /// The chat endpoints answer `403` for a conversation the account may not write to, `404` for one it cannot reach as well as for a route the installed release does not offer, and `507` when the account's quota is exhausted, while every other status than the expected one surfaces as such.
    ///
    /// - Parameters:
    ///     - urlResponse: The response to check.
    ///     - expected: The status the endpoint answers with on success, which differs between them.
    ///
    private func validateChatResponse(_ urlResponse: URLResponse, expecting expected: HTTPStatus) throws {
        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        switch response.status {
            case expected:
                return
            case .forbidden:
                throw RainmakerError.readOnly
            case .notFound:
                throw RainmakerError.notFound
            case .insufficientStorage:
                throw RainmakerError.insufficientStorage
            default:
                throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }
    }

    ///
    /// List the content of the remote directory.
    ///
    private func content(at path: String, depth: UInt = 1) async throws -> [Item] {
        var request = try makeWebDAVRequest(for: path, method: .propfind)
        request.httpBody = try? Data(contentsOf: Self.resourceURL.appendingCompatibility(component: "Bodies").appendingCompatibility(component: "Listing.xml"))
        request.setValue("\(depth)", forHTTPHeaderField: "Depth")

        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .multiStatus else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        let allItems = try ResponseParser.items(from: data, webDAVPathPrefix: webDAVPathPrefix)

        // When fetching metadata about a specific item (depth 0), return the item itself.
        // When listing directory contents (depth > 0), filter out the listed directory itself.
        if depth == 0 {
            return allItems
        }

        let folder = path.pathNames

        return allItems.filter { $0.path.pathNames != folder }
    }

    ///
    /// List the content of the user's trash bin.
    ///
    private func trashContent() async throws -> [TrashItem] {
        var request = try makeWebDAVRequest(for: trashbinAddress, method: .propfind)
        request.httpBody = try? Data(contentsOf: Self.resourceURL.appendingCompatibility(component: "Bodies").appendingCompatibility(component: "Trash.xml"))
        request.setValue("1", forHTTPHeaderField: "Depth")

        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .multiStatus else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        return try ResponseParser.trashItems(from: data, trashbinPathPrefix: trashbinPathPrefix)
    }

    ///
    /// The names of a remote item below the given remote folder, which is what a local item from ``enumerateLocalFiles(at:)`` is matched with.
    ///
    private func names(of item: Item, below folder: String) -> [String] {
        Array(item.path.pathNames.dropFirst(folder.pathNames.count))
    }

    ///
    /// Enumerate local files recursively and return a dictionary mapping the names of their relative paths to their URLs.
    ///
    /// The result of this method decides which remote items ``uploadDirectory(_:to:force:chunkSize:)`` considers orphaned, so an incomplete result must never be reported as a successful enumeration.
    /// Symbolic links are part of the result, but nothing below them.
    ///
    /// - Throws: ``RainmakerError/enumeration(_:_:)`` when the local directory cannot be enumerated at all or when enumerating one of its items fails.
    ///
    private func enumerateLocalFiles(at destination: URL) throws -> [[String]: URL] {
        logger.debug("Enumerating local files at \"\(destination.compatibilityPath(percentEncoded: false))\"...")

        var enumerationErrorItem: URL?
        var enumerationError: (any Error)?

        let localEnumerator = fileManager.enumerator(at: destination, includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey]) { url, error in
            enumerationErrorItem = url
            enumerationError = error
            return false
        }

        // A missing enumerator means the local state could not be determined at all, for example because the directory disappeared or became unreadable after the initial existence check.
        // Returning an empty result in that case would be indistinguishable from a genuinely empty directory, which would make `uploadDirectory(_:to:force:chunkSize:)` classify every remote item as an orphan and delete the entire remote subtree.
        guard let localEnumerator else {
            throw RainmakerError.enumeration(destination, "Failed to enumerate the local directory.")
        }

        var result = [[String]: URL]()
        // Use path components rather than string-prefix arithmetic so that resolving symlinks (e.g. macOS' `/var` → `/private/var`)
        // or other inconsistencies between the supplied destination URL and the URLs yielded by the enumerator do not skew the relative path.
        let destinationComponents = destination.resolvingSymlinksInPath().pathComponents

        for case let fileURL as URL in localEnumerator {
            // Only the folder of the item is resolved, because a symbolic link belongs under its own name rather than under the one of its target.
            let fileComponents = fileURL.deletingLastPathComponent().resolvingSymlinksInPath().pathComponents + [fileURL.lastPathComponent]

            guard fileComponents.count > destinationComponents.count else {
                continue
            }

            let names = Array(fileComponents.dropFirst(destinationComponents.count))
            result[names] = fileURL
            logger.debug("Found \"\(names.joined(separator: "/"))\"")
        }

        // The error handler closure is invoked during iteration, so the check must come after the loop.
        if let enumerationErrorItem, let enumerationError {
            throw RainmakerError.enumeration(enumerationErrorItem, enumerationError.localizedDescription)
        }

        return result
    }

    private func downloadDirectory(_ source: String, to destination: URL, force: Bool) async throws {
        logger.debug("Downloading directory from \"\(source)\" to \"\(destination.compatibilityPath(percentEncoded: false))\" \(force ? "with" : "without") force...")

        if fileManager.fileExists(atPath: destination.compatibilityPath(percentEncoded: false)) == false {
            try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        }

        // A symbolic link stands for the directory it leads to. It is resolved only once it exists, because Foundation removes `..` from the text of any other path, while the system goes to the parent of the directory a link before it leads to.
        let destination = destination.resolvingSymlinksInPath()
        let destinationDirectoryContents = try fileManager.contentsOfDirectory(at: destination, includingPropertiesForKeys: nil)

        if force == false, destinationDirectoryContents.isEmpty == false {
            throw RainmakerError.directoryNotEmpty
        }

        // Enumerate local state recursively.

        let localItems = try enumerateLocalFiles(at: destination)

        // Enumerate remote state recursively.

        let remoteItems: [Item] = try await enumerate(at: source, recursively: true)
        var remoteItemsByNames = [[String]: Item]()

        // The server tells names apart which the local volume may treat as the same, so that one of the files would silently replace the other. Every volume of Apple's platforms does so for composed and decomposed letters, and that of a Mac usually does so for upper and lower case, too, and then for "ß" and "ss" as well.
        // shortcut: volumes in the formats Mac OS Extended and ExFAT keep "ß" and "ss" apart but are treated alike, the variants of Cyrillic letters from U+1C80 to U+1C88 are not recognized, nor are the invisible characters Mac OS Extended ignores (U+200C to U+200F, U+202A to U+202E, U+206A to U+206F and U+FEFF), and what goes through a symbolic link to a folder on another volume is compared like the rest, ask the volumes with a temporary file once that matters.
        let ignoresCase = (try? destination.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]).volumeSupportsCaseSensitiveNames) != true
        var takenNames = Set<[String]>()

        for item in remoteItems {
            let names = names(of: item, below: source)

            guard takenNames.insert(ignoresCase ? names.map { $0.folding(options: .caseInsensitive, locale: nil) } : names).inserted else {
                throw RainmakerError.fileAlreadyExists(destination.appendingCompatibility(path: names.joined(separator: "/")))
            }

            remoteItemsByNames[names] = item
        }

        // Compare and derive actions.
        // Delete local items not present in the remote state or of another kind there, deepest first so a directory is never removed before its still-pending child entries (`removeItem` on a directory removes recursively, which would invalidate the URLs captured for those children and surface as a confusing failure).
        // This comes before the downloads, because a volume which ignores case, as that of a Mac usually does, still finds an item renamed only in the case of its letters under its old name, so the item would be skipped as up to date and then deleted.
        // An item which cannot be deleted, such as a locked one, must not keep the others from arriving, so its error is thrown at the end.

        var firstError: (any Error)?

        if force {
            let orphanedItems = localItems
                .filter { remoteItemsByNames[$0.key]?.isDirectory != isDirectory(at: $0.value.resolvingSymlinksInPath()) }
                .sorted { $0.key.count > $1.key.count }

            for (_, url) in orphanedItems {
                do {
                    try fileManager.removeItem(at: url)
                } catch CocoaError.fileNoSuchFile where (try? fileManager.attributesOfItem(atPath: url.compatibilityPath(percentEncoded: false))) == nil {
                    // The local item was already removed by somebody else. An ExFAT volume reports the same for one which is still there, when its name was written with composed letters.
                } catch {
                    firstError = firstError ?? error
                }
            }
        }

        // An item of another kind is still in the way when it could not be deleted, or when it lies behind a symbolic link to a folder, where nothing is deleted. Nothing can arrive in its place.
        var blockedNames = [[String]]()

        for item in remoteItems {
            let names = names(of: item, below: source)
            let localURL = destination.appendingCompatibility(path: names.joined(separator: "/"))

            // The attributes are those of a symbolic link itself, because one which leads to nothing is in the way of a folder, too.
            if isDirectory(at: localURL.resolvingSymlinksInPath()) != item.isDirectory, (try? fileManager.attributesOfItem(atPath: localURL.compatibilityPath(percentEncoded: false))) != nil {
                firstError = firstError ?? RainmakerError.fileAlreadyExists(localURL)
                blockedNames.append(names)
            }
        }

        let arrivingItems = remoteItems.filter { item in
            let names = names(of: item, below: source)
            return blockedNames.contains { names.starts(with: $0) } == false
        }

        // Create remote directories locally, shallowest first.

        let remoteDirectories = arrivingItems
            .filter(\.isDirectory)
            .sorted { $0.path.pathNames.count < $1.path.pathNames.count }

        for directory in remoteDirectories {
            let localURL = destination.appendingCompatibility(path: names(of: directory, below: source).joined(separator: "/"))

            if fileManager.fileExists(atPath: localURL.compatibilityPath(percentEncoded: false)) == false {
                try fileManager.createDirectory(at: localURL, withIntermediateDirectories: true)
            }
        }

        // Download new and changed files.

        for file in arrivingItems where file.isDirectory == false {
            let localURL = destination.appendingCompatibility(path: names(of: file, below: source).joined(separator: "/"))
            try await downloadFile(file.path, to: localURL, force: force, remoteItem: file)
        }

        if let firstError {
            throw firstError
        }
    }

    ///
    /// Download implementation specifically for files.
    ///
    private func downloadFile(_ source: String, to destination: URL, force: Bool, remoteItem: Item) async throws {
        logger.debug("Downloading file from \"\(source)\" to \"\(destination.compatibilityPath(percentEncoded: false))\" \(force ? "with" : "without") force...")

        // A file never takes the place of a folder, because everything in the folder would be gone.
        try fileManager.assertNotDirectory(at: destination)

        // A symbolic link stands for the file it leads to, whose date counts and which is replaced. Only what exists is resolved, see ``downloadDirectory(_:to:force:)``.
        let exists = fileManager.fileExists(atPath: destination.compatibilityPath(percentEncoded: false))
        let destination = exists ? destination.resolvingSymlinksInPath() : destination

        // Whether a local file with the given attributes is the same version or a newer one, which even a forced download keeps.
        // One from the same second is also kept when the server delivers an empty file, because that can be the same version, see ``upload(_:to:force:chunkSize:)``.
        func isKept(_ attributes: [FileAttributeKey: Any]) -> Bool {
            lead(of: remoteItem, over: attributes).map { $0 <= 0 } ?? (remoteItem.size == 0)
        }

        if force == false {
            // Check for the destination file to not exist before starting a potentially long running download.
            try fileManager.assertFileDoesNotExist(at: destination)
        } else if exists, try isKept(fileManager.attributesOfItem(atPath: destination.compatibilityPath(percentEncoded: false))) {
            return
        }

        let request = try makeWebDAVRequest(for: source, method: .get)
        let (data, urlResponse) = try await session.download(for: request, delegate: nil)

        // The session materializes the payload in a temporary location which would otherwise be left behind on every failure path below.
        // Once the payload has been staged next to its destination this removal silently does nothing.
        defer {
            try? fileManager.removeItem(at: data)
        }

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        // Somebody may have saved a newer version while the download was in progress.
        guard try fileManager.placeDownload(data, at: destination, force: force, unless: isKept) else {
            return
        }

        // Align the local modification date with the remote state for future change detection.
        try fileManager.setAttributes([.modificationDate: remoteItem.modification], ofItemAtPath: destination.compatibilityPath(percentEncoded: false))
    }

    ///
    /// Returns whether the item at the given local URL is a directory.
    ///
    /// This is used to classify the entries returned by ``enumerateLocalFiles(at:)`` which mixes files and directories.
    ///
    private func isDirectory(at url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    ///
    /// Upload implementation specifically for files.
    ///
    /// This is the counterpart of ``downloadFile(_:to:force:remoteItem:)``. It decides whether the remote state calls for an upload at all, and then whether the file is small enough for a single request or has to go through ``uploadFileChunked(_:to:replacing:size:chunkSize:modification:)``.
    ///
    private func uploadFile(_ source: URL, to remoteFilePath: String, force: Bool, chunkSize: Int) async throws {
        logger.debug("Uploading file from \"\(source.compatibilityPath(percentEncoded: false))\" to \"\(remoteFilePath)\" \(force ? "with" : "without") force...")

        // An error names the file as the caller does.
        let sourcePath = source.compatibilityPath(percentEncoded: false)

        // A symbolic link stands for the file it leads to, whose size and date count.
        let source = source.resolvingSymlinksInPath()
        let attributes = try fileManager.attributesOfItem(atPath: source.compatibilityPath(percentEncoded: false))
        let localModification = attributes[.modificationDate] as? Date

        // A pipe, a socket or a device has no size which says when all of its content has been sent, so nothing or only a part of it would arrive.
        guard attributes[.type] as? FileAttributeType == .typeRegular else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: sourcePath])
        }

        // Determine the current remote state to decide on conflicts and skipping.
        let remoteItem = try await existingItem(at: remoteFilePath)
        let remoteAddress = webDAVAddress.appendingCompatibility(path: remoteFilePath)

        if let remoteItem {
            // A file never takes the place of a folder, because everything in the folder would be gone.
            if force == false || remoteItem.isDirectory {
                throw RainmakerError.fileAlreadyExists(remoteAddress)
            }

            // Skip the upload if the remote file is the same version or a newer one.
            if let lead = lead(of: remoteItem, over: attributes), lead >= 0 {
                return
            }
        }

        try checkReadability(at: sourcePath)

        // Called when the server refuses the upload, because it does not hold what was looked up above any more.
        func handleRefusal() async throws {
            guard force else {
                throw RainmakerError.fileAlreadyExists(remoteAddress)
            }

            // That is no conflict when it holds the version which was to be uploaded, for example because a proxy sent the request twice or because the server has completed an earlier upload after all.
            // Without an answer to this lookup the refusal still proves a change, and an error which invites the caller to try again would hide that from the user.
            guard let currentItem = try? await info(remoteFilePath), lead(of: currentItem, over: attributes) == 0 else {
                try Task.checkCancellation()
                throw RainmakerError.destinationChanged(remoteAddress)
            }
        }

        // A file larger than a chunk is not sent in one request but staged in chunks the server assembles, which keeps it within the request size and time limits of the server and any reverse proxy in front of it.
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        let effectiveChunkSize = Self.effectiveChunkSize(for: size, requested: chunkSize)

        if size > effectiveChunkSize {
            do {
                try await uploadFileChunked(source, to: remoteFilePath, replacing: remoteItem, size: size, chunkSize: effectiveChunkSize, modification: localModification)

                // Nextcloud 31 from 31.0.8 on, and 32 to 34 before 32.0.15, 33.0.9 and 34.0.4, can take the `Content-Length: 0` of the last request for the size of a new file when it keeps its files in an object storage, and delivers an empty file from then on. It records the right size when that file is replaced.
                // shortcut: a `404` counts as a file which somebody else has moved or deleted, although a replica of the server's database which lags behind can cause one as well, look again after a pause when that is ever reported.
                if remoteItem == nil, let emptyItem = try await existingItem(at: remoteFilePath), emptyItem.size == 0 {
                    try await uploadFileChunked(source, to: remoteFilePath, replacing: emptyItem, size: size, chunkSize: effectiveChunkSize, modification: localModification)
                }
            } catch RainmakerError.destinationChanged {
                try await handleRefusal()
            }

            return
        }

        var request = try makeWebDAVRequest(for: remoteFilePath, method: .put)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")

        // Preserve the local modification date on the server for future change detection.
        // See ``Date/wholeSecondsSince1970`` for why a modification date is not always representable and is then omitted.
        if let modificationSeconds = localModification?.wholeSecondsSince1970 {
            request.setValue("\(modificationSeconds)", forHTTPHeaderField: "X-OC-Mtime")
        }

        // Somebody else may have saved a version since the lookup above, and the server is asked to refuse the upload then.
        if let remoteItem {
            request.setValue(remoteItem.entityTag, forHTTPHeaderField: "If-Match")
        } else {
            request.setValue("*", forHTTPHeaderField: "If-None-Match")
        }

        let (_, urlResponse) = try await session.upload(for: request, fromFile: source, delegate: nil)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // The server finds neither a missing parent collection nor one which is a file, while WebDAV itself asks for a conflict.
        if response.status == .notFound || response.status == .conflict {
            throw RainmakerError.notFound
        }

        if response.status == .preconditionFailed {
            try await handleRefusal()
            return
        }

        guard response.status == .created || response.status == .noContent else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }
    }

    ///
    /// Returns what the server holds at the given path, or `nil` when there is nothing, which is no error for ``uploadFile(_:to:force:chunkSize:)`` as it is for the callers of ``info(_:)``.
    ///
    private func existingItem(at remotePath: String) async throws -> Item? {
        do {
            return try await info(remotePath)
        } catch RainmakerError.notFound {
            return nil
        }
    }

    ///
    /// Make sure that a local file can be read, before anything on the server is changed for it.
    ///
    /// `URLSession` does not report a file it cannot open but sends an empty body, which leaves an empty file on the server, also in place of a good one.
    /// ``uploadFile(_:to:force:chunkSize:)`` therefore calls this before it sends a file, and ``uploadDirectory(_:to:force:chunkSize:)`` before it deletes a remote item to put files in its place.
    ///
    /// shortcut: a file which disappears between this and the moment the session opens it still arrives empty, send it from a copy if that ever happens.
    ///
    /// - Throws: A `CocoaError` with the code `fileReadUnknown` when the file cannot be opened.
    ///
    private func checkReadability(at path: String) throws {
        guard let handle = FileHandle(forReadingAtPath: path) else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSFilePathErrorKey: path])
        }

        try handle.close()
    }

    ///
    /// Returns by how many seconds the version of a file on the server is newer than the local one, which is negative when it is older and `0` when both are the same version.
    ///
    /// ``downloadFile(_:to:force:remoteItem:)`` and ``uploadFile(_:to:force:chunkSize:)`` skip a file when its destination holds the same version or a newer one, and transfer it in every other case, except that a download does not replace a local file with an empty one from the same second.
    /// The server keeps modification dates in whole seconds, so the fraction of the local one does not count. A file changed twice within a second is only told apart by its size.
    ///
    /// - Parameters:
    ///     - remoteItem: The item on the server.
    ///     - attributes: The attributes of the local file as `FileManager` returns them.
    ///
    /// - Returns: `nil` when nobody can tell which version is newer, because both are from the same second but differ in size, or when the item on the server is a folder.
    ///
    private func lead(of remoteItem: Item, over attributes: [FileAttributeKey: Any]) -> TimeInterval? {
        guard remoteItem.isDirectory == false, let localModification = attributes[.modificationDate] as? Date else {
            return nil
        }

        let lead = remoteItem.modification.timeIntervalSince1970 - localModification.timeIntervalSince1970.rounded(.down)

        guard lead != 0 || remoteItem.size == (attributes[.size] as? NSNumber)?.uint64Value else {
            return nil
        }

        return lead
    }

    ///
    /// Upload implementation specifically for directories.
    ///
    /// This is the counterpart of ``downloadDirectory(_:to:force:)``.
    ///
    private func uploadDirectory(_ source: URL, to destination: String, force: Bool, chunkSize: Int) async throws {
        logger.debug("Uploading directory from \"\(source.compatibilityPath(percentEncoded: false))\" to \"\(destination)\" \(force ? "with" : "without") force...")

        // Ensure the remote destination directory exists, tolerating the case where it already does.
        if destination.pathNames.isEmpty == false {
            do {
                try await createDirectory(destination)
            } catch RainmakerError.fileAlreadyExists {
                // The destination directory already exists which is acceptable.
            }
        }

        // Cancel on a non-empty remote destination unless overwriting is forced.
        if force == false {
            let existingRemoteItems: [Item] = try await enumerate(at: destination, recursively: false)

            if existingRemoteItems.isEmpty == false {
                throw RainmakerError.directoryNotEmpty
            }
        }

        // Enumerate the remote state recursively to skip what is up to date and for later orphan detection.
        let remoteItems: [Item] = try await enumerate(at: destination, recursively: true)
        let remoteItemsByNames = Dictionary(remoteItems.map { (names(of: $0, below: destination), $0) }) { first, _ in first }

        // Enumerate the local state recursively. This dictionary contains both files and directories which are classified individually below.
        let localItems = try enumerateLocalFiles(at: source)
        let localDirectories = localItems.filter { isDirectory(at: $0.value) }
        let localFiles = localItems.filter { (try? $0.value.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
        // What is neither, such as a symbolic link to a folder or to nothing, has no content to send. It is left out, so what the server holds in its place is none of the orphans below.
        let omittedNames = localItems.keys.filter { localDirectories[$0] == nil && localFiles[$0] == nil }

        // The remote path of a local item.
        func remotePath(of names: [String]) -> String {
            "/" + (destination.pathNames + names).joined(separator: "/")
        }

        // Delete remote items which are of another kind locally. This comes first, because neither can a file take the place of a folder, nor a folder the one of a file.
        if force {
            let replacedItems = remoteItems.filter { ($0.isDirectory ? localFiles : localDirectories)[names(of: $0, below: destination)] != nil }

            // All of the files which take their places are checked before the first of them goes, because the server would hold neither of the two when the upload ends in between.
            for item in replacedItems {
                let itemNames = names(of: item, below: destination)

                for (names, file) in localFiles where names.starts(with: itemNames) {
                    try checkReadability(at: file.compatibilityPath(percentEncoded: false))
                }
            }

            for item in replacedItems {
                try await delete(item.path)
            }
        }

        // Create the missing directories on the remote, shallowest first so a parent always precedes its children.
        for (names, _) in localDirectories.sorted(by: { $0.key.count < $1.key.count }) where remoteItemsByNames[names]?.isDirectory != true {
            do {
                try await createDirectory(remotePath(of: names))
            } catch RainmakerError.fileAlreadyExists {
                // The remote directory already exists which is acceptable.
            }
        }

        // Upload new and changed files.
        for (names, localURL) in localFiles {
            // The listing already tells most of the unchanged files, which saves a request for each of them.
            if force, let remoteItem = remoteItemsByNames[names], let lead = try lead(of: remoteItem, over: fileManager.attributesOfItem(atPath: localURL.resolvingSymlinksInPath().compatibilityPath(percentEncoded: false))), lead >= 0 {
                continue
            }

            try await uploadFile(localURL, to: remotePath(of: names), force: force, chunkSize: chunkSize)
        }

        // Delete remote items not present in the local state, deepest first so a directory is never removed before its still-pending child entries (deleting a directory removes its contents recursively, which would invalidate the paths captured for those children).
        if force {
            let orphanedItems = remoteItems
                .filter { item in
                    let names = names(of: item, below: destination)
                    return localItems[names] == nil && omittedNames.contains { names.starts(with: $0) } == false
                }
                .sorted { $0.path.pathNames.count > $1.path.pathNames.count }

            for item in orphanedItems {
                do {
                    try await delete(item.path)
                } catch RainmakerError.notFound {
                    // The remote item was already removed together with a parent directory.
                }
            }
        }
    }

    ///
    /// The chunk size actually used for a file of the given size when the given one was requested.
    ///
    /// The requested size is raised to ``minimumChunkSize`` and beyond that as far as needed for the file to fit into ``maximumChunkCount`` chunks. It is never lowered, so a caller who has read ``ChunkedUpload/maxSize`` and stays below it keeps what they asked for.
    ///
    static func effectiveChunkSize(for size: Int64, requested chunkSize: Int) -> Int64 {
        let smallestFitting = (size + Self.maximumChunkCount - 1) / Self.maximumChunkCount
        return max(Int64(chunkSize), Int64(Self.minimumChunkSize), smallestFitting)
    }

    ///
    /// How long ``finishUploadTransfer(_:destination:replacing:totalSize:modification:)`` waits for the server to assemble a file of the given size.
    ///
    /// It allows 180 seconds for every 1,000,000,000 bytes, but never less than 300 seconds and never more than 1800 seconds. That is what the Nextcloud desktop client allows for the same request in `PropagateUploadFileCommon::adjustLastJobTimeout` with its default settings.
    /// An experiment with a server which answers late showed that this interval of the request applies even when the `timeoutIntervalForRequest` of the session's configuration is shorter.
    ///
    static func assemblyTimeout(forTotalSize size: Int64) -> TimeInterval {
        min(max(300, Double(size) / 1_000_000_000 * 180), 1800)
    }

    ///
    /// The name, without an extension, under which ``sendFile(_:toConversation:caption:)`` uploads the draft of a file.
    ///
    /// It is derived from the given path, which consists of the conversation and the name of the file, the size and the modification date, so that the same version of a file always gets the same name and a changed one another.
    ///
    static func draftName(for path: String, size: Int64, modification: Date?) -> String {
        String(Data("\(path)\n\(size)\n\(modification?.wholeSecondsSince1970 ?? 0)".utf8).sha256HexString.prefix(32))
    }

    ///
    /// Upload a single large file in chunks which the server assembles into the file at the given remote path.
    ///
    /// This is the chunked counterpart of the single request in ``uploadFile(_:to:force:chunkSize:)``, which decides between the two. The transfer follows the server's chunked upload protocol: a folder is created below ``uploadsAddress``, every chunk is sent into it under its one-based position, and a final move of the folder's virtual `.file` makes the server assemble the chunks into the destination. A failure or a cancellation before the final move removes the folder again through ``cleanUp(within:_:)``.
    ///
    /// The folder has a random name, so that a new attempt never meets the chunks of the last one. The server may still be assembling them, and removing them then can leave a file behind which is cut off. The name also has to be unique on the whole server, because one backed by an object storage keeps track of an upload by the name of its folder alone, for all accounts together.
    /// The price is that no later attempt removes a folder which was left behind, be it because the connection was lost or because the outcome is open. It stays until the server discards it.
    ///
    /// Every request names the destination of a new file in its `Destination` header, which is what makes a server backed by an object storage stream the chunks there instead of assembling them.
    /// An existing file is only named along with an empty chunk, which is sent in advance, and in the final move, because such a server would write the chunks straight into it. The old version would be listed with a wrong size before all of them have arrived, and Nextcloud 31 and 32, 33 before 33.0.11, 34 before 34.0.6 and 35 before 35.0.3 would leave a file behind which nobody can read when they encrypt their files.
    /// Every chunk and the final move also name the total size in `OC-Total-Length`. A server which assembles the chunks compares it with the quota as soon as one of them names the destination, and with the assembled size before it puts the file in place.
    ///
    /// The file is checked for changes once every chunk has been read, because a file which changed underneath the transfer would be assembled from chunks of two different versions. Such a transfer is abandoned with ``RainmakerError/sourceChanged(_:)`` rather than finalized.
    ///
    /// The outcome is open when the final move is not answered, be it because of a timeout, a lost connection or a cancellation, or when it is answered with a status which does not prove that the server refused it, such as one a reverse proxy sends when it does not want to wait any longer. The server may still be reading the chunks then, and would put a file in place which is cut off if they were removed, so ``finishUploadTransfer(_:destination:replacing:totalSize:modification:)`` leaves the folder to the server, which removes it once the file is assembled.
    /// Until then the destination can be complete, old or cut off. Only the size and the date of the uploaded file prove that it has arrived. The old ones, or no file at all, prove nothing, because the server updates them last.
    ///
    private func uploadFileChunked(_ source: URL, to remoteFilePath: String, replacing remoteItem: Item?, size: Int64, chunkSize: Int64, modification: Date?) async throws {
        let destination = webDAVAddress.appendingCompatibility(path: remoteFilePath)
        let transfer = uploadsAddress.appendingCompatibility(path: UUID().uuidString, directoryHint: .notDirectory)
        logger.debug("Uploading \(size) bytes in chunks of \(chunkSize) bytes via \"\(transfer.absoluteString)\"...")

        let streamingDestination = remoteItem == nil ? destination : nil
        try await createUploadTransfer(at: transfer, destination: streamingDestination)

        // Nothing is assembled yet when one of these steps fails, so the chunks can go. The last step is not among them, because it decides itself what a failure means for the chunks.
        do {
            let handle = try FileHandle(forReadingFrom: source)

            defer {
                try? handle.close()
            }

            // The chunks of an existing file do not name the destination, so the server would compare its size with the quota only after all of them have arrived. An empty chunk asks for that in advance.
            // Its position is the one after the last chunk, because it would wipe a chunk of the same name when a proxy sends it once more later.
            if remoteItem != nil {
                let emptyChunk = try stageChunk(from: handle, of: source, length: 0)

                defer {
                    try? fileManager.removeItem(at: emptyChunk)
                }

                do {
                    try await uploadChunk(at: emptyChunk, position: Int((size - 1) / chunkSize) + 2, transfer: transfer, destination: destination, totalSize: size)
                } catch RainmakerError.unexpectedStatus(code: 412) {
                    // A server which streams chunks refuses one which names the destination when the folder was created without it, and compares nothing.
                }
            }

            var offset: Int64 = 0
            var position = 1

            while offset < size {
                let length = min(chunkSize, size - offset)
                let staged = try stageChunk(from: handle, of: source, length: length)

                defer {
                    try? fileManager.removeItem(at: staged)
                }

                try await uploadChunk(at: staged, position: position, transfer: transfer, destination: streamingDestination, totalSize: size)
                offset += length
                position += 1
            }

            // The attributes are read again rather than the sent bytes being compared, because a file replaced in place by one of the same size would otherwise go unnoticed.
            let attributes = try fileManager.attributesOfItem(atPath: source.compatibilityPath(percentEncoded: false))

            guard (attributes[.size] as? NSNumber)?.int64Value == size, attributes[.modificationDate] as? Date == modification else {
                throw RainmakerError.sourceChanged(source)
            }

            // The last step could not tell a request which was never sent from one without an answer, and would leave the chunks behind.
            try Task.checkCancellation()
        } catch {
            // The folder is removed on a best effort basis so that a failed transfer does not occupy the server's storage until the server expires it.
            await cleanUp { try await self.deleteUploadTransfer(transfer) }
            throw error
        }

        try await finishUploadTransfer(transfer, destination: destination, replacing: remoteItem, totalSize: size, modification: modification)
    }

    ///
    /// Copy the next `length` bytes from the given handle into a temporary file and return its location.
    ///
    /// A chunk is staged as a file of its own so that it can be sent the same way a whole file is, streamed from disk by the session rather than held in memory, and the copy goes through a buffer of ``stagingBufferSize`` for the same reason. The caller removes the staged file once it has been sent.
    ///
    /// - Throws: ``RainmakerError/sourceChanged(_:)`` when the file ends before `length` bytes could be read, which means it shrank since its size was determined.
    ///
    private func stageChunk(from handle: FileHandle, of source: URL, length: Int64) throws -> URL {
        let location = fileManager.temporaryDirectory.appendingCompatibility(component: ".rainmaker-\(UUID().uuidString).chunk", directoryHint: .notDirectory)
        try Data().write(to: location)

        do {
            let output = try FileHandle(forWritingTo: location)

            defer {
                try? output.close()
            }

            var remaining = length

            while remaining > 0 {
                try Task.checkCancellation()

                let count = Int(min(Int64(Self.stagingBufferSize), remaining))

                guard let buffer = try handle.read(upToCount: count), buffer.isEmpty == false else {
                    throw RainmakerError.sourceChanged(source)
                }

                try output.write(contentsOf: buffer)
                remaining -= Int64(buffer.count)
            }
        } catch {
            try? fileManager.removeItem(at: location)
            throw error
        }

        return location
    }

    ///
    /// Create the folder a chunked upload is staged in.
    ///
    /// The destination of a new file is named already here because a server backed by an object storage decides at this point where the chunks are streamed to. A server keeping its files locally ignores it.
    ///
    private func createUploadTransfer(at transfer: URL, destination: URL?) async throws {
        var request = try makeWebDAVRequest(for: transfer, method: .mkcol)
        request.setValue(destination?.absoluteString, forHTTPHeaderField: "Destination")

        let (_, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // The name is new, so a folder which exists already was created by this very request, which a proxy sent twice.
        guard response.status == .created || response.status == .methodNotAllowed else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }
    }

    ///
    /// Send one staged chunk into the transfer folder under its one-based position, which is the order the server assembles the chunks in.
    ///
    private func uploadChunk(at staged: URL, position: Int, transfer: URL, destination: URL?, totalSize: Int64) async throws {
        var request = try makeWebDAVRequest(for: transfer.appendingCompatibility(path: String(position), directoryHint: .notDirectory), method: .put)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.setValue(destination?.absoluteString, forHTTPHeaderField: "Destination")
        request.setValue(String(totalSize), forHTTPHeaderField: "OC-Total-Length")

        let (data, urlResponse) = try await session.upload(for: request, fromFile: staged, delegate: nil)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // The server looks for the folder of the destination with every chunk which names it. It answers the same way when the folder of the chunks is gone.
        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        // A chunk answers 201 Created, or 204 No Content when a proxy sent it before.
        // A server which streams it into an object storage answers 200 OK, because it ends the request before it sends the status it has set. With a body, 200 OK comes from something in front of the server, which may have kept the chunk from it.
        guard (response.status == .ok && data.isEmpty) || response.status == .created || response.status == .noContent else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }
    }

    ///
    /// Make the server assemble the chunks of a transfer into the destination file, which also removes the transfer folder.
    ///
    /// The server answers only once it has assembled the file, which is why this request waits for up to ``assemblyTimeout(forTotalSize:)`` rather than for the time the session allows.
    /// The transfer folder is removed here only when the server refuses to assemble the chunks, because any other failure leaves open whether it still reads them.
    ///
    private func finishUploadTransfer(_ transfer: URL, destination: URL, replacing remoteItem: Item?, totalSize: Int64, modification: Date?) async throws {
        var request = try makeWebDAVRequest(for: transfer.appendingCompatibility(path: ".file", directoryHint: .notDirectory), method: .move)
        request.timeoutInterval = Self.assemblyTimeout(forTotalSize: totalSize)
        request.setValue(destination.absoluteString, forHTTPHeaderField: "Destination")
        request.setValue(remoteItem == nil ? "F" : "T", forHTTPHeaderField: "Overwrite")
        request.setValue(String(totalSize), forHTTPHeaderField: "OC-Total-Length")

        // Only the version which was looked up may be overwritten, as with the single request of a small file. `If-Match` would ask for that of the chunks, because they are what is moved.
        if let remoteItem {
            request.setValue("<\(destination.absoluteString)> ([\(remoteItem.entityTag)])", forHTTPHeaderField: "If")
        }

        // Preserve the local modification date on the server for future change detection, exactly as the single request of a small file does.
        if let modificationSeconds = modification?.wholeSecondsSince1970 {
            request.setValue("\(modificationSeconds)", forHTTPHeaderField: "X-OC-Mtime")
        }

        let (_, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // Assembling answers 201 Created for a new file or 204 No Content for an overwritten one.
        if response.status == .created || response.status == .noContent {
            return
        }

        // Only these prove that the server refused to assemble the chunks, so that they are of no use any more.
        // It may still be reading them after any other one: a proxy answers with `408` or `504` when it does not want to wait any longer, and with `423` when it sent the request once more meanwhile, because the file is locked until it is assembled.
        // A `404` proves nothing either: the server answers with it when somebody else deleted the destination, but a proxy may do so at any time.
        if [.badRequest, .forbidden, .conflict, .preconditionFailed, .unsupportedMediaType].contains(response.status) {
            await cleanUp { try await self.deleteUploadTransfer(transfer) }
        }

        // A missing parent collection makes the server respond with a conflict.
        if response.status == .conflict {
            throw RainmakerError.notFound
        }

        // Somebody else changed the destination during the transfer. The server does not find the version the request names when they deleted it.
        if response.status == .preconditionFailed || (response.status == .notFound && remoteItem != nil) {
            throw RainmakerError.destinationChanged(destination)
        }

        throw RainmakerError.unexpectedStatus(code: response.statusCode)
    }

    ///
    /// Remove the folder of a transfer together with every chunk in it.
    ///
    /// A folder which is already gone is not an error: the server removes it by itself once the chunks have been assembled, and a stale one after one to two days, provided that its background jobs run.
    ///
    private func deleteUploadTransfer(_ transfer: URL) async throws {
        let request = try makeWebDAVRequest(for: transfer, method: .delete)
        let (_, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        guard response.status == .noContent || response.status == .notFound else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }
    }

    ///
    /// Remove what a failed or cancelled call has left on the server, before that call reports its error.
    ///
    /// A failure of the removal is not reported, because it must not mask the error of the call.
    ///
    /// - Parameters:
    ///     - seconds: How long to wait for the server. The call does not end before, so without a connection this should not take as long as a request does by default.
    ///     - removal: Sends the request which removes it.
    ///
    func cleanUp(within seconds: TimeInterval = 10, _ removal: @escaping @Sendable () async throws -> Void) async {
        // A request of a cancelled task fails at once, so the removal gets a task of its own, which does not inherit the cancellation. It is awaited because the process may end with the call, and because another attempt at sending a file uses the same draft.
        let task = Task {
            _ = try? await removal()
        }

        // The timeout of a request would not do, because it does not count while a session with `waitsForConnectivity` has no connection.
        let limit = Task {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            task.cancel()
        }

        await task.value
        limit.cancel()
    }

    // MARK: - Factory Methods

    ///
    /// Create a new URL request object with some basics configured consistently.
    ///
    private func makeRequest(for url: URL, method: Method) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        // Every request authenticates itself, so cookies have no part to play and are refused in both directions. Accepting them is actively harmful: a request to an app's own API makes the server open a session and send its cookies back, and a later WebDAV request carrying them is authenticated through that session instead of through its own credentials, which then fails the server's cross-site request check. The symptom is a WebDAV call answering 401 or 412 for no reason other than an unrelated call having preceded it. OCS requests avoid this by announcing themselves as such, which no other endpoint has an equivalent for.
        request.httpShouldHandleCookies = false

        return request
    }

    ///
    /// Set up a request for an OCS endpoint which takes its parameters as a JSON body, such as those of the Talk app which create or send something.
    ///
    /// This is ``makeOCSRequest(for:method:queryItems:)`` with the body encoded by ``jsonEncoder`` and announced as such, which the server reads the parameters of an OCS endpoint from just as it reads them from a query. A body is used rather than a query because what is sent, a chat message for one, can be far longer than an address may be.
    ///
    func makeOCSRequest(for path: String, method: Method, jsonBody: some Encodable) throws -> URLRequest {
        var request = try makeOCSRequest(for: path, method: method)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try jsonEncoder.encode(jsonBody)

        return request
    }

    ///
    /// Set up a URL request specifically for WebDAV interaction with an absolute URL.
    ///
    /// This is the shared implementation behind ``makeWebDAVRequest(for:method:)`` and the trash bin operations, which target a different WebDAV root than the account's files.
    ///
    private func makeWebDAVRequest(for url: URL, method: Method) throws -> URLRequest {
        try requireCredentials()

        var request = makeRequest(for: url, method: method)
        request.setValue("application/xml", forHTTPHeaderField: "Accept")
        request.setValue("application/xml", forHTTPHeaderField: "Content-Type")
        addCredentials(to: &request)

        return request
    }

    ///
    /// Attach the credentials to `request`, if there are any.
    ///
    /// The server answers refused credentials with a challenge, and `URLSession` then sends the same request once more by itself, which the server counts as another failed login until it locks out every client behind the same internet address.
    /// A request which claims to come from a script gets a challenge `URLSession` does not know, and is sent only once.
    ///
    private func addCredentials(to request: inout URLRequest) {
        guard let user, let password else {
            return
        }

        request.setValue("Basic \(Data("\(user):\(password)".utf8).base64EncodedString())", forHTTPHeaderField: "Authorization")
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
    }

    // MARK: - Initializers

    ///
    /// Create a new server object.
    ///
    /// Every request authenticates itself and refuses cookies, so one session can be shared by the ``Server`` objects of several accounts. Requests which must not be answered from a cache, such as those of the notes features and the retrieval of avatars and of attachments through ``attachment(at:ofNote:)``, bypass the session's `URLCache`, but bypassing it does not keep the session from storing their responses in it. A session's cache is keyed by URL alone, while the same URL may stand for different files for different accounts, because the path of an attachment is resolved relative to the account's own folders, and the default configuration of `URLSession` keeps its cache on disk, where the attachments of private notes would outlive the session. A session shared by several accounts, or one which handles private files, should therefore keep no cache at all:
    ///
    /// ```swift
    /// let configuration = URLSessionConfiguration.ephemeral
    /// configuration.urlCache = nil
    /// configuration.httpCookieStorage = nil
    /// configuration.httpShouldSetCookies = false
    ///
    /// let session = URLSession(configuration: configuration)
    /// let server = Server(address: address, password: password, user: user, session: session)
    /// ```
    ///
    /// The ephemeral session this creates when none is given keeps its cache in memory only and is not shared with any other ``Server``.
    ///
    /// - Parameters:
    ///     - address: The address of the Nextcloud server, including the path of one which is installed in a subfolder, e.g. `https://example.com/nextcloud`.
    ///     - password: In most cases, this is the app password and not the account password.
    ///     - user: The Nextcloud login name used to identify as.
    ///     - userId: The identifier of the account, which ``currentUser()`` returns. Pass it when the login name can be another one, such as an email address, because many servers find neither the files nor the trash bin of the account otherwise. Defaults to `nil`, which stands for `user`.
    ///     - session: A ``Requesting`` object (e.g. a `URLSession`) to use for network requests. Defaults to a new ephemeral `URLSession`. Let running calls end before you invalidate it, because one which fails can still send a request, such as that which removes the chunks of an upload, and an invalidated `URLSession` terminates the app then.
    ///     - webSocket: A ``WebSocketConnecting`` object (e.g. a `URLSession`) to open the `notify_push` WebSocket with, used by ``events(_:)`` with the ``ServerEventTransport/automatic`` transport on every platform but watchOS. It is a separate parameter from `session` only because a `URLSession` typed as `any Requesting` does not expose its WebSocket features. Defaults to a new ephemeral `URLSession`, matching `session`, since notify_push authenticates over the socket itself and needs no persistent cookie, credential, or cache storage.
    ///     - userAgent: The user agent to report as in HTTP request headers.
    ///
    public init(address: URL, password: String? = nil, user: String? = nil, userId: String? = nil, session: any Requesting = URLSession(configuration: .ephemeral), webSocket: any WebSocketConnecting = URLSession(configuration: .ephemeral), userAgent: String = "Rainmaker") {
        self.address = address
        jsonDecoder = JSONDecoder()

        // Every JSON date the server sends is ISO 8601, so the strategy belongs on the shared decoder rather than on a throwaway one per endpoint. It is set once here and never changed afterwards, which keeps the decoder as safe to share across calls as it already was.
        jsonDecoder.dateDecodingStrategy = .iso8601

        // The encoder mirrors the decoder for the same reasons, so a date round-trips in the form the server reads and writes elsewhere.
        jsonEncoder = JSONEncoder()
        jsonEncoder.dateEncodingStrategy = .iso8601

        self.password = password
        self.session = session
        self.webSocket = webSocket
        self.user = user
        self.userId = userId
        self.userAgent = userAgent
        OCSAddress = address.appendingCompatibility(path: "/ocs/v2.php/", directoryHint: .isDirectory)
        appsAddress = address.appendingCompatibility(path: "/index.php/apps/", directoryHint: .isDirectory)

        let account = userId ?? user ?? ""
        webDAVAddress = address.appendingCompatibility(path: "/remote.php/dav/files/\(account)", directoryHint: .isDirectory)
        webDAVPathPrefix = "/remote.php/dav/files/\(account)"
        trashbinAddress = address.appendingCompatibility(path: "/remote.php/dav/trashbin/\(account)/trash", directoryHint: .isDirectory)
        trashbinPathPrefix = "/remote.php/dav/trashbin/\(account)/trash"
        trashbinRestoreAddress = address.appendingCompatibility(path: "/remote.php/dav/trashbin/\(account)/restore", directoryHint: .isDirectory)
        uploadsAddress = address.appendingCompatibility(path: "/remote.php/dav/uploads/\(account)", directoryHint: .isDirectory)
    }
}

// MARK: - Serving

extension Server: Serving {
    ///
    /// Download a file or a directory including its contents from the server to the local file system.
    ///
    /// This can be used as a one-way synchronization mechanism to replicate remote content locally.
    /// In combination with the enumeration methods, a metadata-only synchronization is also possible.
    ///
    /// This method behaves differently given its arguments:
    ///
    /// | Type | Source | Destination | Force | Behavior |
    /// | - | - | - | - | - |
    /// | File | Exists | No equally named local item | any | Download into the destination directory |
    /// | File | Exists | Contains file with same name | `false` | Cancel with conflict error |
    /// | File | Exists | Contains file with same name | `true` | Skip if the local file is unchanged or newer than the remote file, overwrite otherwise |
    /// | File | Exists | Contains directory with same name | any | Cancel with conflict error |
    /// | Directory | Exists | Empty or absent | any | Download content of source directory into destination directory |
    /// | Directory | Exists | Not empty | `false` | Cancel with conflict error |
    /// | Directory | Exists | Not empty | `true` | Delete local items which are not present in the remote state or which are a file there and a directory here or the other way around, overwrite local files which differ from their remote counterparts unless they are newer, download files which are missing locally |
    /// | Directory | Contains names the local volume treats as the same | any | any | Cancel with conflict error |
    ///
    /// A forced download of a directory deletes everything in the destination which the source does not contain, so the destination should hold nothing but the copy.
    ///
    /// A downloaded file gets the modification date it has on the server so that future synchronization runs can detect unchanged files.
    /// The server keeps it in whole seconds, so a local file counts as unchanged when it is from the same second as the remote file and has the same size.
    /// One from the same second with another size is overwritten, because nobody can tell which of the two is newer.
    /// Only an empty remote file does not overwrite it, because some servers deliver a large file empty, see ``upload(_:to:force:chunkSize:)``.
    /// A newer local file is kept even when it was saved only while its remote counterpart was being downloaded.
    ///
    /// Everybody can read a new file when everybody can read other new files, but only its owner can change it, even in a folder which a group shares.
    /// A replaced file keeps its permissions.
    ///
    /// A symbolic link in the destination stands for what it leads to: a file replaces the one the link leads to, and the content of a directory goes into the directory the link leads to, in which nothing is deleted.
    /// A file in there which is a directory on the server, or the other way around, stays, so its remote counterpart does not arrive.
    /// When two remote files are the same local file through a link, only one of them stays.
    /// With `force`, a link which leads to nothing makes way, and a link without a counterpart in the remote state is deleted, but never what it leads to.
    ///
    /// A destination which is a symbolic link itself stands for the directory it leads to, so everything else in there is deleted when a directory is downloaded with `force`.
    ///
    /// The server tells names apart which can be the same one for the local volume, such as `Photo.jpg` and `photo.jpg` for that of most Macs, where one file would silently replace the other.
    /// A directory with such names is refused before anything is downloaded, replaced or deleted.
    ///
    /// - Parameters:
    ///     - source: The file or root directory to download.
    ///       This can be either a file or a directory.
    ///     - destination: The directory in the local file system to download to.
    ///       For a single file, this directory has to exist. For a directory, it is created automatically when it does not yet exist, together with its parents.
    ///       The content of the source is placed directly into that directory.
    ///     - force: Whether the local state should be overwritten with the remote state or not. This is `false` by default.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when the source does not exist on the server.
    ///     - ``RainmakerError/fileAlreadyExists(_:)`` when a file is downloaded and an equally named file already exists in the destination directory while `force` is `false`, or an equally named directory in any case.
    ///     - ``RainmakerError/fileAlreadyExists(_:)`` when a directory is downloaded which contains names the local volume treats as the same.
    ///     - ``RainmakerError/fileAlreadyExists(_:)`` when a file behind a symbolic link is in the way of a directory, or the other way around. Everything which does not need its place has arrived by then.
    ///     - ``RainmakerError/directoryNotEmpty`` when a directory is downloaded into a non-empty directory while `force` is `false`.
    ///     - The error of the file system when a local item which has to go cannot be deleted. Everything which does not need its place has arrived by then.
    ///     - The error of the file system when an item cannot be written, for example into a directory without the permission for it or in place of a locked file. This ends the download at once, so the items after it do not arrive.
    ///     - ``RainmakerError/enumeration(_:_:)`` when a directory in the destination cannot be read. Nothing is downloaded or deleted then.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response.
    ///     - `URLError` with the code `cancelled` or `CancellationError` when the calling task is cancelled.
    ///
    public func download(_ source: String, to destination: URL, force: Bool = false) async throws {
        try requireCredentials()
        logger.debug("Downloading \"\(source)\" to \"\(destination.compatibilityPath(percentEncoded: false))\"...")
        let item = try await info(source)

        if item.isDirectory {
            try await downloadDirectory(source, to: destination, force: force)
        } else {
            // The name is that of the path rather than ``Item/name``, which only is what the server displays and could even lead out of the destination.
            guard let name = item.path.pathNames.last else {
                throw RainmakerError.notFound
            }

            try await downloadFile(source, to: destination.appendingCompatibility(component: name), force: force, remoteItem: item)
        }
    }

    ///
    /// Upload a file or a directory including its contents from the local file system to the server.
    ///
    /// This is the counterpart of ``download(_:to:force:)`` and can be used as a one-way synchronization mechanism to replicate local content remotely.
    ///
    /// This method behaves differently given its arguments:
    ///
    /// | Type | Source | Destination | Force | Behavior |
    /// | - | - | - | - | - |
    /// | File | Exists | No equally named remote item | any | Upload into the destination directory |
    /// | File | Exists | Contains item with same name | `false` | Cancel with conflict error |
    /// | File | Exists | Contains file with same name | `true` | Skip if the remote file is unchanged or newer than the local file, overwrite otherwise |
    /// | File | Exists | Contains directory with same name | `true` | Cancel with conflict error |
    /// | File | Larger than `chunkSize` | any | any | As above, but sent in chunks the server assembles |
    /// | Directory | Exists | Empty or absent | any | Upload content of source directory into destination directory |
    /// | Directory | Exists | Not empty | `false` | Cancel with conflict error |
    /// | Directory | Exists | Not empty | `true` | Delete remote items which are not present in the local state or which are a file here and a directory there or the other way around, overwrite remote files which differ from their local counterparts unless they are newer, upload files which are missing remotely |
    ///
    /// A forced upload of a directory deletes everything in the destination which the source does not contain, so the destination should hold nothing but the copy.
    /// An error ends the upload of a directory at once, so the files after it do not arrive. What the source does not contain is deleted only after every file has arrived, while a remote item which is of another kind in the source is deleted before the first file is sent.
    /// Without `force`, nothing is overwritten or deleted, not even a file which somebody else adds to the destination while the upload is running.
    /// With `force`, a file on the server is only overwritten in the version which is there when the upload of its local counterpart begins. When somebody else changes, deletes or adds it after that, it stays as they left it and the upload ends with ``RainmakerError/destinationChanged(_:)``, unless it is the very version which was to be uploaded. This does not cover what is changed directly on an external storage which the server is not set to check for changes, because the server does not notice it. Nor does it cover a large file which another client replaces in chunks on a server which passes them on to an S3 compatible object storage, because the entity tag of the file stays the same then.
    ///
    /// > Warning: An external storage of the server may ignore the case of names. There, a forced upload of a directory loses an item which was renamed only in the case of its letters since the last one, without an error: the server takes the new name for the item it already holds, which is then deleted because the source does not contain the old name.
    ///
    /// The local modification date of an uploaded file is preserved on the server via the `X-OC-Mtime` header so that future synchronization runs can detect unchanged files.
    /// The server keeps it in whole seconds, so a remote file counts as unchanged when it is from the same second as the local file and has the same size.
    /// One from the same second with another size is overwritten, because nobody can tell which of the two is newer.
    /// The header is omitted for a modification date up to 86400 seconds after the Unix epoch, which the server refuses, and for one which cannot be expressed as a whole number of seconds. The server records the upload time instead then. Its copy counts as newer from then on, so a changed version which keeps such a date, as every file of a Nix store does, is not uploaded any more, not even with `force`, and no error says so.
    ///
    /// A symbolic link is uploaded under its own name as the file it leads to, and one given as the source may also lead to a directory.
    /// In a directory, links to other directories and broken ones are left out, and what the server holds in their place stays there, even with `force`. The same goes for pipes, sockets and devices. With `force`, a directory takes the place of a remote file even when everything in it is left out.
    ///
    /// A file larger than `chunkSize` is not sent in a single request but as a sequence of chunks the server assembles once the last one has arrived, which keeps uploads of large files within the request size and time limits of the server and any reverse proxy in front of it.
    /// The chunks are staged in a folder below ``uploadsAddress``, of which every attempt has one of its own, and sent one after another. That folder is removed again when the upload fails or is cancelled before all of them have arrived, or when the server refuses to assemble them, unless it does so with `423` or `507`, somebody else deleted the file on the server meanwhile or the server cannot be reached any more. The upload ends after that, or after ten seconds without an answer. When the server passes the chunks of a new file on to an S3 compatible object storage, their content can stay there after a failed upload, even when the folder is gone.
    /// The chunk size is raised to ``minimumChunkSize`` when a smaller one is requested, because a server backed by an object storage rejects smaller chunks, and beyond that as far as needed for the file to fit into the ten thousand chunks a transfer may consist of. It should not exceed the ``ChunkedUpload/maxSize`` the server advertises, which is not enforced here because the server does not enforce it either.
    /// A file which changes while it is being uploaded is not assembled on the server; the upload fails with ``RainmakerError/sourceChanged(_:)`` instead.
    /// The server answers the last request only once it has assembled the file. The upload allows it five to 30 minutes for that, depending on the size of the file and even when the session allows less for a request, but a reverse proxy in front of the server may end the wait earlier with `504`.
    /// Nextcloud 31 from 31.0.8 on, and 32 to 34 before 32.0.15, 33.0.9 and 34.0.4, can take a new file for empty when it keeps its files in an object storage, and delivers it empty from then on. A new file which was sent in chunks is therefore looked up afterwards, and sent a second time when the server takes it for empty. If that fails, or if the last request is not answered, the empty file stays. Upload the file again with `force` then instead of deleting the empty one, because a new file could end up empty again. Delete it first only when its date is newer than that of the local file, because even a forced upload skips it then.
    ///
    /// > Important: An upload which ends with an error of the session, such as a timeout, a lost connection or a cancellation, or with ``RainmakerError/unexpectedStatus(code:)`` can leave its outcome open, because the server may still finish it. Chunks it may still be assembling are left to it then, and the destination can be complete, old or cut off.
    /// > Only the size and the date of the uploaded file, as ``info(_:)`` returns them, prove that it has arrived. The old ones, or no file at all, prove nothing, because the server updates them last, when it may already have replaced the content.
    /// > Give the server as long as the upload itself allows it, which is up to 30 minutes, and then upload the file again. Doing so earlier does the file no harm, because every attempt sends chunks of its own, but it can fail while the server still finishes the last one, for example with `423`, or without `force` with ``RainmakerError/fileAlreadyExists(_:)`` because the file of the last one is there by then. The server discards chunks which are left behind, also by an attempt refused with `423`, after one to two days, provided that its background jobs run.
    /// > When ``info(_:)`` shows a newer date than that of the uploaded file by then, and another size, the server holds only the beginning of the file, or a version somebody else has saved meanwhile. If it is cut off, delete it with ``delete(_:)`` before uploading the file again, because even a forced upload skips a newer file without an error.
    /// > The error does not name the file, so compare all files with those on the server after the upload of a directory.
    ///
    /// - Parameters:
    ///     - source: The file or root directory in the local file system to upload.
    ///       This can be either a file or a directory.
    ///     - destination: The remote directory to upload into.
    ///       For a single file, this directory has to exist. For a directory, it is created automatically when it does not yet exist, while its parent has to exist.
    ///       The content of the source is placed directly into that directory.
    ///     - force: Whether the remote state should be overwritten with the local state or not. This is `false` by default.
    ///     - chunkSize: The size in bytes of the chunks a file larger than this is uploaded in. Defaults to ``defaultChunkSize``.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when the local source, the remote directory for a single file or the parent of the one for a directory does not exist.
    ///     - ``RainmakerError/enumeration(_:_:)`` when a directory in the source cannot be read. Nothing is uploaded, overwritten or deleted then.
    ///     - ``RainmakerError/fileAlreadyExists(_:)`` when an equally named remote item already exists in the place of an uploaded file while `force` is `false`, even if it appeared only during the upload.
    ///     - ``RainmakerError/fileAlreadyExists(_:)`` when a single file is uploaded and an equally named remote directory exists, whatever `force` is.
    ///     - ``RainmakerError/directoryNotEmpty`` when a directory is uploaded into a non-empty remote directory while `force` is `false`.
    ///     - ``RainmakerError/destinationChanged(_:)`` when somebody else changed, deleted or added a file on the server while its local counterpart was being uploaded and `force` is `true`.
    ///     - ``RainmakerError/sourceChanged(_:)`` when a file changed while it was being uploaded in chunks.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response, such as `400` for a name the server refuses, see ``FileNaming``, or `507` when the account's quota is exhausted.
    ///     - `CocoaError` with the code `fileReadUnknown`, whose `filePath` names the file, when a file which has to be sent cannot be opened, or when the source is neither a file nor a directory but a pipe, a socket or a device. The server's version of the file stays as it is.
    ///     - `URLError` with the code `cancelled` or `CancellationError` when the calling task is cancelled.
    ///
    public func upload(_ source: URL, to destination: String, force: Bool = false, chunkSize: Int = Server.defaultChunkSize) async throws {
        try requireCredentials()
        logger.debug("Uploading \"\(source.compatibilityPath(percentEncoded: false))\" to \"\(destination)\"...")

        var isDirectory: ObjCBool = false

        guard fileManager.fileExists(atPath: source.compatibilityPath(percentEncoded: false), isDirectory: &isDirectory) else {
            throw RainmakerError.notFound
        }

        if isDirectory.boolValue {
            try await uploadDirectory(source.resolvingSymlinksInPath(), to: destination, force: force, chunkSize: chunkSize)
        } else {
            let remoteFilePath = "/" + (destination.pathNames + [source.lastPathComponent]).joined(separator: "/")
            try await uploadFile(source, to: remoteFilePath, force: force, chunkSize: chunkSize)
        }
    }

    ///
    /// Returns items in the given path.
    ///
    /// The use of an asynchronous stream makes it suitable for paginated and continuous processing without waiting for all results to come in first.
    /// This can also avoid peaks in memory usage.
    ///
    /// Cancelling the task which iterates the stream, or dropping the stream before its end, ends the requests as well.
    /// A cancelled iteration ends without an error, so check `Task.isCancelled` before taking the items received for all of them.
    ///
    /// No item is ever left out. When the server does not tell what identifies one of them, its version or what the account may do with it, the listing fails instead, because a missing item would pass for a deleted one.
    ///
    /// - Parameters:
    ///     - path: The root directory to enter.
    ///     - recursively: Whether subdirectories should be traversed, too.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set. Only this error is thrown by the call itself, every other one by the iteration of the stream.
    ///     - ``RainmakerError/notFound`` when nothing exists at the given path.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other unexpected server response.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the answer does not describe every item as an ``Item``.
    ///
    /// ## Usage
    ///
    /// You can either process items asynchronously as they arrive:
    ///
    /// ```swift
    /// let stream: AsyncThrowingStream<Item, Error> = try await server.enumerate(at: "/", recursively: false)
    ///
    /// for try await item in stream {
    ///     print(item)
    /// }
    /// ```
    ///
    /// Or you can collect all items in an array before processing them at once:
    ///
    /// ```swift
    /// let items: [Item] = try await server.enumerate(at: "/", recursively: false)
    ///
    /// for item in items {
    ///     print(item)
    /// }
    /// ```
    ///
    public func enumerate(at path: String, recursively: Bool) async throws -> AsyncThrowingStream<Item, Error> {
        try requireCredentials()

        logger.debug("Enumerating items\(recursively ? " recursively" : "") at path: \(path)")

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let items = try await content(at: path)

                    for item in items {
                        // The iteration of a subdirectory below ends without an error when it is cancelled, so without this check the next one would still be requested.
                        try Task.checkCancellation()
                        continuation.yield(item)

                        guard recursively, item.isDirectory else {
                            continue
                        }

                        logger.debug("Entering subdirectory: \(item.path)")
                        let nestedItems: AsyncThrowingStream<Item, Error> = try await enumerate(at: item.path, recursively: true)

                        for try await nestedItem in nestedItems {
                            continuation.yield(nestedItem)
                        }
                    }

                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    ///
    /// A convenience wrapper that aggregates all items first before returning.
    ///
    /// > Warning: It is recommended to use the equally named streaming alternative which returns an `AsyncThrowingStream` whenever possible.
    /// Using this method may result in high memory peaks in case of large hierarchies in recursive enumeration.
    ///
    /// - Parameters:
    ///     - path: The root directory to enter.
    ///     - recursively: Whether subdirectories should be traversed, too.
    ///
    /// - Returns: All items found at the given path (and, optionally, in its subdirectories) collected in an array.
    ///
    /// - Throws:
    ///     - `CancellationError` when the calling task is cancelled before all items were found.
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when nothing exists at the given path.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other unexpected server response.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the answer does not describe every item as an ``Item``. No item is ever left out, because it would pass for a deleted one.
    ///
    public func enumerate(at path: String, recursively: Bool) async throws -> [Item] {
        var items = [Item]()
        let stream: AsyncThrowingStream<Item, Error> = try await enumerate(at: path, recursively: recursively)

        for try await item in stream {
            items.append(item)
        }

        // The iteration of a stream ends without an error in a cancelled task, and what it found by then must not pass for everything there is.
        try Task.checkCancellation()

        return items
    }

    ///
    /// Retrieve the information about a single specific item itself.
    ///
    /// This does not retrieve actual content but only metadata.
    ///
    /// - Parameters:
    ///     - path: The item to retrieve the metadata of.
    ///
    /// - Returns: The metadata for the specific item identified by the given path.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when nothing exists at the given path.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other unexpected server response.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the answer does not describe an ``Item``.
    ///
    public func info(_ path: String) async throws -> Item {
        try requireCredentials()
        logger.debug("Fetching information about \(path)")
        let items = try await content(at: path, depth: 0)

        guard let item = items.first else {
            throw RainmakerError.responseDecodingFailed(reason: "Expected at least one item to be found but there was none.")
        }

        return item
    }

    ///
    /// Create a new directory at the given remote path.
    ///
    /// Only a single directory level is created, so the parent directory must already exist.
    /// This maps to a WebDAV `MKCOL` request against the target path.
    ///
    /// - Parameters:
    ///     - path: The remote path of the directory to create.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/fileAlreadyExists(_:)`` when a file or directory already exists at the given path.
    ///     - ``RainmakerError/notFound`` when the parent directory does not exist.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other unexpected server response, such as `400` for a name the server refuses, see ``FileNaming``.
    ///
    public func createDirectory(_ path: String) async throws {
        try requireCredentials()
        logger.debug("Creating directory at \(path)")

        let url = webDAVAddress.appendingCompatibility(path: path)
        let request = try makeWebDAVRequest(for: path, method: .mkcol)
        let (_, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        if response.status == .methodNotAllowed {
            throw RainmakerError.fileAlreadyExists(url)
        }

        if response.status == .conflict {
            throw RainmakerError.notFound
        }

        guard response.status == .created else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }
    }

    ///
    /// Delete a remote item.
    ///
    /// Deleting a directory removes it together with all of its contents recursively.
    /// The server moves a deleted item to the trash bin of the account, from which ``restore(_:)-(TrashItem)`` brings it back.
    /// On a server without a trash bin, which the ``Trashing`` capability tells, the item is gone for good.
    ///
    /// - Parameters:
    ///     - path: The remote path of the file or directory to delete.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when no item exists at the given path.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response.
    ///
    public func delete(_ path: String) async throws {
        try requireCredentials()
        logger.debug("Deleting \(path)")

        let request = try makeWebDAVRequest(for: path, method: .delete)
        let (_, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .noContent else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }
    }

    ///
    /// Relocate (move and/or rename) a remote file or directory to another remote path on the server.
    ///
    /// Both `source` and `destination` are remote paths on the same account.
    /// This performs a server-side WebDAV `MOVE`; nothing is downloaded locally.
    /// It works identically for files and for directories (collections), relocating the whole subtree in a single request.
    /// Renaming is just a move whose destination has a different last path component.
    ///
    /// This method behaves differently given its arguments:
    ///
    /// | Source | Destination | Overwrite | Behavior |
    /// | - | - | - | - |
    /// | Exists | Free | any | Relocate the item to the destination path |
    /// | Exists | Occupied | `true` | Replace the existing destination with the source |
    /// | Exists | Occupied | `false` | Cancel with conflict error |
    /// | Missing | any | any | Cancel with not found error |
    ///
    /// - Parameters:
    ///     - source: The remote path of the file or directory to relocate.
    ///     - destination: The remote path of the item after the move, including its name, rather than the directory to move it into. A differing last path component renames the item.
    ///     - overwrite: Whether an item already present at the destination may be replaced. A directory there is deleted together with everything in it, also when a file takes its place.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when the source or the destination's parent directory does not exist.
    ///     - ``RainmakerError/destinationExists(_:)`` when the destination is occupied and `overwrite` is `false`.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response, such as `400` for a name the server refuses, see ``FileNaming``.
    ///
    public func move(_ source: String, to destination: String, overwrite: Bool) async throws {
        try requireCredentials()
        logger.debug("Moving \(source) to \(destination)")

        // The Destination header must carry the absolute, percent-encoded target URL.
        let destinationURL = webDAVAddress.appendingCompatibility(path: destination)

        var request = try makeWebDAVRequest(for: source, method: .move)
        request.setValue(destinationURL.absoluteString, forHTTPHeaderField: "Destination")
        request.setValue(overwrite ? "T" : "F", forHTTPHeaderField: "Overwrite")

        let (_, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // The source does not exist.
        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        // The destination's parent collection does not exist.
        if response.status == .conflict {
            throw RainmakerError.notFound
        }

        // The destination is occupied and overwriting was not requested.
        if response.status == .preconditionFailed {
            throw RainmakerError.destinationExists(destinationURL)
        }

        // A successful move responds 201 Created (relocated) or 204 No Content (overwrote an existing item).
        guard response.status == .created || response.status == .noContent else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }
    }

    ///
    /// List the items currently in the user's trash bin.
    ///
    /// On Nextcloud, deleting an item moves it to the trash bin from where it can be restored or permanently removed.
    /// Whether the trash bin is available can be checked in advance via the ``Trashing`` capability, e.g. `try await capabilities().get(Trashing.self)?.undelete`.
    ///
    /// - Returns: The trashed items in the order returned by the server.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when the trash bin is unavailable.
    ///     - Any other error that might occur during retrieval.
    ///
    public func trash() async throws -> [TrashItem] {
        try requireCredentials()
        logger.debug("Listing trash bin contents...")
        return try await trashContent()
    }

    ///
    /// Restore a trashed item back to its original location.
    ///
    /// The server restores the item to its ``TrashItem/originalLocation``.
    /// When the directory it was in does not exist any more, or when the account may not add anything to it, the item goes into the root directory instead.
    /// When its name is taken there, the server gives it another one, such as `Readme (restored).md`.
    ///
    /// - Parameters:
    ///     - id: The identifier of the trashed item to restore, as exposed by ``TrashItem/id``.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when no such trashed item exists or the trash bin is unavailable.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response.
    ///
    public func restore(_ id: String) async throws {
        try requireCredentials()
        logger.debug("Restoring trashed item \(id)")

        // Restoring is a MOVE into the restore collection. The destination name is ignored by the server, which restores the item to its original location.
        let source = trashbinAddress.appendingCompatibility(path: id, directoryHint: .notDirectory)
        let destination = trashbinRestoreAddress.appendingCompatibility(path: id, directoryHint: .notDirectory)

        var request = try makeWebDAVRequest(for: source, method: .move)
        request.setValue(destination.absoluteString, forHTTPHeaderField: "Destination")

        let (_, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // The trashed item does not exist.
        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        // The restore collection's parent does not exist, e.g. the trash bin is unavailable.
        if response.status == .conflict {
            throw RainmakerError.notFound
        }

        // A successful restore responds 201 Created or 204 No Content.
        guard response.status == .created || response.status == .noContent else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }
    }

    ///
    /// Restore a trashed item back to its original location.
    ///
    /// This is a convenience wrapper around ``restore(_:)-(String)`` using the item's ``TrashItem/id``.
    ///
    /// - Parameters:
    ///     - item: The trashed item to restore.
    ///
    /// - Throws: The same errors as ``restore(_:)-(String)``.
    ///
    public func restore(_ item: TrashItem) async throws {
        try await restore(item.id)
    }

    ///
    /// Permanently empty the entire trash bin.
    ///
    /// This removes every trashed item and cannot be undone.
    /// An administrator can forbid it, which ``Trashing/deleteFromTrash`` tells in advance. The server answers with `403` then.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any non-success response.
    ///
    public func emptyTrash() async throws {
        try requireCredentials()
        logger.debug("Emptying trash bin...")

        let request = try makeWebDAVRequest(for: trashbinAddress, method: .delete)
        let (_, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        guard response.status == .noContent else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }
    }

    ///
    /// Begin a login flow, which yields an app password once the user granted access in a browser.
    ///
    /// This is the first step of the [login flow v2](https://docs.nextcloud.com/server/latest/developer_manual/client_apis/LoginFlow/index.html), which needs no credentials and is therefore available on a ``Server`` created without ``user`` and ``password``.
    /// Present ``LoginFlow/entry`` to the user in a browser, then pass the returned ``LoginFlow`` to ``awaitGrant(of:interval:deadline:)``, which waits for the ``LoginResult``, or call ``poll(_:)`` repeatedly in a loop of your own.
    /// The server forgets a flow 20 minutes after it began, so a client should stop polling by then and begin a new flow if the user still wants to log in.
    ///
    /// This is a single request which runs within the calling task, so cancelling that task cancels it.
    ///
    /// - Returns: The addresses and the token of the new login flow.
    ///
    /// - Throws:
    ///     - ``RainmakerError/notFound`` when the server answers that it does not know the endpoint, which is the case for an address which does not point to the root of a Nextcloud server.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other status than `200`.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server answers with something other than a login flow, for example the HTML page of a web server which is not Nextcloud.
    ///
    public func login() async throws -> LoginFlow {
        logger.debug("Fetching login information...")

        let url = address.appendingCompatibility(path: "index.php/login/v2", directoryHint: .notDirectory)
        let request = makeRequest(for: url, method: .post)
        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        let dataTransferObject: LoginFlowResponse

        do {
            dataTransferObject = try jsonDecoder.decode(LoginFlowResponse.self, from: data)
        } catch {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not answer with a login flow, so it is probably not a Nextcloud server.")
        }

        return LoginFlow(endpoint: dataTransferObject.poll.endpoint, entry: dataTransferObject.login, token: dataTransferObject.poll.token)
    }

    ///
    /// Fetch the status of the server from `status.php`, including whether it is installed and in maintenance.
    ///
    /// This needs no credentials and is therefore available on a ``Server`` created without ``user`` and ``password``, like ``login()``.
    /// A client can use it to check whether an address points to a Nextcloud server at all before it begins a login flow, and to tell a maintenance window from a credential problem: a server in maintenance answers requests with a maintenance page, so a failure during maintenance says nothing about the credentials of an account.
    ///
    /// This is a single request which runs within the calling task, so cancelling that task cancels it.
    ///
    /// - Returns: The status of the server as a ``ServerStatus``.
    ///
    /// - Throws:
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any status other than `200`.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server answers with something other than a status, for example the HTML page of a web server which is not Nextcloud.
    ///
    public func status() async throws -> ServerStatus {
        logger.debug("Fetching the server status...")

        let url = address.appendingCompatibility(path: "status.php", directoryHint: .notDirectory)
        let request = makeRequest(for: url, method: .get)
        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        let dataTransferObject: StatusResponse

        do {
            dataTransferObject = try jsonDecoder.decode(StatusResponse.self, from: data)
        } catch {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not answer with a status, so it is probably not a Nextcloud server.")
        }

        return ServerStatus(isInstalled: dataTransferObject.installed, isInMaintenance: dataTransferObject.maintenance, needsDatabaseUpgrade: dataTransferObject.needsDbUpgrade, version: dataTransferObject.versionstring, productName: dataTransferObject.productname)
    }

    ///
    /// Fetch the capabilities advertised by the server.
    ///
    /// Works with or without credentials: when this ``Server`` was created without a user name and password the capabilities are fetched anonymously, which returns the subset of capabilities the server exposes to unauthenticated clients.
    /// When credentials are present the full, account-scoped set is returned.
    /// Many releases of Nextcloud answer refused credentials of an account with two-factor authentication with the anonymous subset instead of an error, so call ``currentUser()`` to check credentials.
    ///
    /// - Returns: A ``CapabilitySet`` exposing the server ``Version`` and the advertised capabilities, queryable via ``CapabilitySet/get(_:)``.
    ///
    /// - Throws:
    ///     - ``RainmakerError/notFound`` when the server answers `404`, for example because the address does not point to the root of a Nextcloud server.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response, such as `401` when the server rejects the credentials or `503` during maintenance.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the answer is not what Nextcloud sends, such as the page of a login portal.
    ///     - Any other error that might occur during retrieval.
    ///
    public func capabilities() async throws -> CapabilitySet {
        logger.debug("Fetching server capabilities...")

        let request = try makeOCSRequest(for: "cloud/capabilities", method: .get)
        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        // Decode the parts of the OCS envelope with a known, stable shape: the status and the version.
        let envelope = try decodePayload(CapabilitiesResponse.self, from: data, describing: "its capabilities")

        guard envelope.ocs.meta.status == "ok" else {
            throw RainmakerError.responseDecodingFailed(reason: "OCS request failed (\(envelope.ocs.meta.statuscode)): \(envelope.ocs.meta.message ?? "No message.")")
        }

        // The capabilities object itself is open-ended, so keep its raw bytes for on-demand parsing.
        guard
            let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let ocs = root["ocs"] as? [String: Any],
            let payload = ocs["data"] as? [String: Any],
            let capabilities = payload["capabilities"]
        else {
            throw RainmakerError.responseDecodingFailed(reason: "Missing capabilities in OCS response.")
        }

        let raw = try JSONSerialization.data(withJSONObject: capabilities)

        return CapabilitySet(version: envelope.ocs.data.version, raw: raw)
    }

    ///
    /// Fetch the apps navigation entries the server advertises for the authenticated user.
    ///
    /// These are the server apps (e.g. Files, Photos, Activity) which a client can surface in its own navigation.
    /// Credentials are required: the underlying OCS endpoint rejects unauthenticated requests.
    ///
    /// - Returns: The navigation items in the order returned by the server.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when the server answers `404`, for example because the address does not point to the root of a Nextcloud server.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response, such as `401` when the server rejects the credentials.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the answer is not what Nextcloud sends, such as the page of a login portal.
    ///     - Any other error that might occur during retrieval.
    ///
    public func navigation() async throws -> [NavigationItem] {
        try requireCredentials()
        logger.debug("Fetching apps navigation...")

        let request = try makeOCSRequest(for: "core/navigation/apps", method: .get)
        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        let envelope = try decodePayload(NavigationResponse.self, from: data, describing: "the apps navigation")

        guard envelope.ocs.meta.status == "ok" else {
            throw RainmakerError.responseDecodingFailed(reason: "OCS request failed (\(envelope.ocs.meta.statuscode)): \(envelope.ocs.meta.message ?? "No message.")")
        }

        return envelope.ocs.data
    }

    ///
    /// Fetch the identifier and the display name of the account this ``Server`` authenticates as.
    ///
    /// The identifier of an account is not necessarily the name it logs in with: a server can accept an email address or a login attribute of an LDAP directory as the login name, which is what ``user`` and ``LoginResult/name`` then hold, while the server keys the account by an identifier of its own.
    /// That identifier is what ``User/id`` carries here, and it is what the server expects wherever it names an account, so pass it rather than the login name to ``userAvatar(_:size:darkTheme:)``, and as ``userId`` to every ``Server`` created for the account, which finds its files by it.
    ///
    /// This is a single request without any state, so it can be called on its own, for example once after a login flow completed, and cancelling the calling task cancels it.
    ///
    /// - Returns: The account as a ``User`` with its identifier and its display name, which is the identifier again when the account has no display name of its own.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any non-success response, such as `401` when the server rejects the credentials.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server answers with something other than the details of an account.
    ///     - Any other error that might occur during retrieval.
    ///
    public func currentUser() async throws -> User {
        try requireCredentials()
        logger.debug("Fetching the current user...")

        let request = try makeOCSRequest(for: "cloud/user", method: .get)
        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // Unlike the endpoints of optional apps, this one is part of every installation, so a missing route is not a condition of its own and every other status, the rejected credentials included, surfaces as such.
        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        let envelope: CurrentUserResponse

        do {
            envelope = try jsonDecoder.decode(CurrentUserResponse.self, from: data)
        } catch {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not answer with the details of the current user.")
        }

        guard envelope.ocs.meta.status == "ok" else {
            throw RainmakerError.responseDecodingFailed(reason: "OCS request failed (\(envelope.ocs.meta.statuscode)): \(envelope.ocs.meta.message ?? "No message.")")
        }

        return User(id: envelope.ocs.data.id, displayName: envelope.ocs.data.displayname)
    }

    ///
    /// List the notifications currently queued for the authenticated user.
    ///
    /// These are provided by the server's bundled notifications app, which is not necessarily installed or enabled. Whether it is available can be checked in advance via the ``Notifications`` capability, e.g. `try await capabilities().contains(Notifications.self)`. When the app is unavailable the underlying endpoint does not exist and this call throws ``RainmakerError/notFound``.
    ///
    /// The server returns the 25 newest notifications at most, so there can be more of them than the returned array holds.
    ///
    /// Credentials are required: notifications are user-scoped and the underlying OCS endpoint rejects unauthenticated requests.
    ///
    /// - Returns: The queued notifications in the order returned by the server, newest first.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when the notifications app is not available on the server.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response, such as `401` when the server rejects the credentials.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the answer is not what Nextcloud sends, such as the page of a login portal.
    ///     - Any other error that might occur during retrieval.
    ///
    public func notifications() async throws -> [NotificationItem] {
        try requireCredentials()
        logger.debug("Fetching user notifications...")

        let request = try makeOCSRequest(for: "apps/notifications/api/v2/notifications", method: .get)
        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // The endpoint only exists while the notifications app is installed and enabled, so its absence surfaces as a not found error.
        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        let envelope = try decodePayload(NotificationsResponse.self, from: data, describing: "a list of notifications")

        guard envelope.ocs.meta.status == "ok" else {
            throw RainmakerError.responseDecodingFailed(reason: "OCS request failed (\(envelope.ocs.meta.statuscode)): \(envelope.ocs.meta.message ?? "No message.")")
        }

        return envelope.ocs.data
    }

    ///
    /// List the Nextcloud Talk conversations the authenticated user takes part in.
    ///
    /// These are provided by the server's Talk app which, like the notes app, is not part of a Nextcloud installation and has to be installed separately. Whether it is available can be checked in advance via the ``Talk`` capability, e.g. `try await capabilities().contains(Talk.self)`. When the app is unavailable the underlying endpoint does not exist and this call throws ``RainmakerError/notFound``.
    ///
    /// Every conversation the user takes part in is returned, including the ones the server maintains on its own: the Talk app's own release notes as a ``ConversationType/changelog`` conversation and the account's ``ConversationType/noteToSelf``. Downstream projects can derive whether there are any conversations and how many from the returned array via `isEmpty` and `count`.
    ///
    /// The image of a conversation is retrieved separately through ``conversationAvatar(_:darkTheme:)``.
    ///
    /// Credentials are required: conversations are user-scoped and the underlying OCS endpoint rejects unauthenticated requests.
    ///
    /// - Returns: The conversations in the order returned by the server, which the server does not sort deliberately. A client presenting a conversation list is expected to sort it itself, e.g. by ``Conversation/lastActivity`` descending.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when the Talk app is not available on the server.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the answer is not what Nextcloud sends, such as the page of a login portal.
    ///     - Any other error that might occur during retrieval.
    ///
    public func conversations() async throws -> [Conversation] {
        try requireCredentials()
        logger.debug("Fetching Talk conversations...")

        let request = try makeOCSRequest(for: "apps/spreed/api/v4/room", method: .get)
        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // The endpoint only exists while the Talk app is installed and enabled, so its absence surfaces as a not found error.
        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        let envelope = try decodePayload(ConversationsResponse.self, from: data, describing: "a list of conversations")

        guard envelope.ocs.meta.status == "ok" else {
            throw RainmakerError.responseDecodingFailed(reason: "OCS request failed (\(envelope.ocs.meta.statuscode)): \(envelope.ocs.meta.message ?? "No message.")")
        }

        return envelope.ocs.data
    }

    ///
    /// Retrieve the image of a single Nextcloud Talk conversation.
    ///
    /// The server resolves which image a conversation has, so this returns whatever it decided on and a client renders it as it comes: a picture a moderator uploaded, an emoji picked in the web interface, the other person's avatar in a ``ConversationType/oneToOne`` conversation, or an icon generated from the kind of conversation it is. The generated icons and the emoji avatars are SVG documents rather than bitmaps, which makes ``ConversationAvatar/contentType`` the field to look at before turning the bytes into an image.
    ///
    /// Each call bypasses the local HTTP cache, because the server permits caching these responses for a day even when the image changes sooner.
    /// Cache the returned image between displays and refresh it when ``Conversation/avatarVersion`` changes or a bounded cache lifetime expires, for example after one day.
    /// An unchanged version is not sufficient to keep an image indefinitely, and for a ``ConversationType/oneToOne`` conversation it says nothing whatsoever: the server derives that marker from the path of a generic icon, so it is identical for every such conversation and never moves when the other person changes their profile picture.
    /// Cache entries must therefore distinguish the server, account, conversation token and appearance rather than the version alone.
    ///
    /// Note that this is served by version 1 of the Talk API while ``conversations()`` is served by version 4. The two are versioned independently.
    ///
    /// Credentials are required, and the same availability considerations as for ``conversations()`` apply.
    ///
    /// - Parameters:
    ///     - token: The ``Conversation/token`` of the conversation to retrieve the image of.
    ///     - darkTheme: Whether to retrieve the variant meant for a dark appearance. Defaults to `false`.
    ///
    /// - Returns: The image bytes together with their MIME type.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when no such conversation exists, it is not accessible to the authenticated user, or the Talk app is not available on the server. The server answers `404` in all of those cases, so they are deliberately not told apart.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server does not state the type of the image it sent.
    ///     - Any other error that might occur during retrieval.
    ///
    public func conversationAvatar(_ token: String, darkTheme: Bool = false) async throws -> ConversationAvatar {
        try requireCredentials()
        logger.debug("Fetching the avatar of Talk conversation \(token)...")

        // The dark variant has a sub-route of its own, which the query parameter the endpoint also accepts is deliberately not used for: a path tells the two responses apart wherever requests are keyed by their URL, a query does not.
        let path = darkTheme ? "apps/spreed/api/v1/room/\(token)/avatar/dark" : "apps/spreed/api/v1/room/\(token)/avatar"
        var request = try makeOCSRequest(for: path, method: .get)

        // Talk caches these responses for a day. The caller decides when to refresh an image, so do not reuse an older response from URLSession's cache.
        request.cachePolicy = .reloadIgnoringLocalCacheData

        // The response is an image rather than an OCS payload, so the JSON every other request announces would be a lie. The server answers its error envelope as XML in return, which is why nothing below parses a body.
        request.setValue("*/*", forHTTPHeaderField: "Accept")

        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // The endpoint answers the same way for a conversation which does not exist, one this account cannot reach, and a server without the Talk app, so all of those surface as a not found error.
        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        // Without a stated type the bytes cannot be turned into an image, and guessing between a bitmap and the SVG documents this endpoint commonly serves would be worse than reporting the gap.
        guard let contentType = response.value(forHTTPHeaderField: "Content-Type") else {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not state the type of the conversation avatar it sent.")
        }

        return ConversationAvatar(data: data, contentType: contentType)
    }

    ///
    /// Load the latest messages of a Nextcloud Talk conversation.
    ///
    /// This is what a client shows as the recent history of a conversation, for example a widget rendering the last few messages under a conversation's name: each returned ``ChatMessage`` carries the ``ChatMessage/message`` with its `{placeholder}` markers, the ``ChatMessage/messageParameters`` resolving them, the ``ChatMessage/actorDisplayName`` of who sent it, its ``ChatMessage/timestamp``, ``ChatMessage/reactions`` and whether it was deleted.
    ///
    /// The messages come back in the order the server sends them, newest first, so a client rendering them chronologically reverses the array. The newest of them is usually the conversation's ``Conversation/lastMessage``.
    /// System messages are among them and count towards `limit`, such as those saying that somebody joined, reacted, or edited or deleted a message. ``ChatMessage/systemMessage`` tells what each of them announces and is `nil` for every other message, and Talk asks clients not to show ``ChatMessage/SystemMessage/messageEdited`` and ``ChatMessage/SystemMessage/messageDeleted``.
    /// The server caps `limit` at 200 on the releases this library supports, so asking for more silently returns fewer.
    /// The request sends `lookIntoFuture=0`, so the server loads the latest messages without polling for new ones and leaves the read marker, the notifications and the online status of the user untouched, which is what lets a client poll for the latest messages without clearing the conversation's unread state.
    ///
    /// This is a single request without any state, and cancelling the calling task cancels it.
    ///
    /// Note that this is served by version 1 of the Talk API while ``conversations()`` is served by version 4. The two are versioned independently.
    ///
    /// Credentials are required, and the same availability considerations as for ``conversations()`` apply.
    ///
    /// - Parameters:
    ///     - token: The ``Conversation/token`` of the conversation to load the messages of, as listed by ``conversations()``.
    ///     - limit: How many of the latest messages to load. Defaults to `100`.
    ///
    /// - Returns: The latest messages of the conversation, newest first, which is empty when nothing has been sent yet.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when no such conversation exists, the account does not take part in it, or the Talk app is not available on the server. The server answers `404` in all of those cases, so they are deliberately not told apart.
    ///     - ``RainmakerError/readOnly`` when the account may not use Talk, because the server answers `403` then.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response, such as `412` while the conversation's lobby keeps the account out.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server answers with something other than a list of messages.
    ///     - Any other error that might occur during retrieval.
    ///
    public func messages(ofConversation token: String, limit: Int = 100) async throws -> [ChatMessage] {
        try requireCredentials()
        logger.debug("Fetching the latest \(limit) messages of Talk conversation \(token)...")

        // `lookIntoFuture=0` loads the `limit` most recent messages instead of polling for new ones after a known message, and keeps the server from moving the read marker, marking notifications read or setting the user status online.
        let queryItems = [URLQueryItem(name: "lookIntoFuture", value: "0"), URLQueryItem(name: "limit", value: "\(limit)")]
        let request = try makeOCSRequest(for: "apps/spreed/api/v1/chat/\(token)", method: .get, queryItems: queryItems)
        let (data, urlResponse) = try await session.data(for: request)

        // An empty history is answered with `304` and no body, which is not an error.
        if (urlResponse as? HTTPURLResponse)?.statusCode == 304 { return [] }

        try validateChatResponse(urlResponse, expecting: .ok)

        let envelope: ChatMessagesResponse

        do {
            envelope = try jsonDecoder.decode(ChatMessagesResponse.self, from: data)
        } catch {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not answer with the messages of the conversation: \(error)")
        }

        guard envelope.ocs.meta.status == "ok" else {
            throw RainmakerError.responseDecodingFailed(reason: "OCS request failed (\(envelope.ocs.meta.statuscode)): \(envelope.ocs.meta.message ?? "No message.")")
        }

        return envelope.ocs.data
    }

    ///
    /// Search the users of the server whose name or identifier matches the given term, for example to pick the person ``createConversation(with:)`` starts a conversation with.
    ///
    /// This asks the server's autocompletion the way the Talk clients do when a new conversation is started, so that the server ranks and filters the results for that purpose. Only user accounts are searched, which is the kind the server searches for unless told otherwise, so groups, teams and email addresses never appear.
    ///
    /// What the server reveals is up to its sharing settings: an administrator can turn the enumeration of users off, in which case only a full match of a name, an identifier or an email address is found, or limit it to people sharing a group with the account or in its phone book. Exact matches come first. The server usually returns no more than ten users, so a longer term can find somebody who is missing, and it never returns the account itself.
    /// The display name is the label the server shows for a match, which can carry a disambiguating suffix such as an email address in parentheses when the term matched one of the user's additional email addresses.
    ///
    /// This is a single request without any state, and cancelling the calling task cancels it.
    ///
    /// - Parameters:
    ///     - term: What to search for, such as part of a display name or an identifier.
    ///
    /// - Returns: The matching users with their identifiers, which ``createConversation(with:)`` and ``userAvatar(_:size:darkTheme:)`` expect, and their display names.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any non-success response.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server answers with something other than a list of users.
    ///     - Any other error that might occur during retrieval.
    ///
    public func searchUsers(_ term: String) async throws -> [User] {
        try requireCredentials()
        logger.debug("Searching users matching \"\(term)\"...")

        // A new Talk conversation is the context the Talk clients search in when they start one, and naming it lets the server tailor its results to that.
        let queryItems = [
            URLQueryItem(name: "search", value: term),
            URLQueryItem(name: "itemType", value: "call"),
            URLQueryItem(name: "itemId", value: "new"),
        ]

        let request = try makeOCSRequest(for: "core/autocomplete/get", method: .get, queryItems: queryItems)
        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // The autocompletion is part of every installation, so a missing route is not a condition of its own.
        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        let envelope: UserSearchResponse

        do {
            envelope = try jsonDecoder.decode(UserSearchResponse.self, from: data)
        } catch {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not answer with the users matching the search.")
        }

        guard envelope.ocs.meta.status == "ok" else {
            throw RainmakerError.responseDecodingFailed(reason: "OCS request failed (\(envelope.ocs.meta.statuscode)): \(envelope.ocs.meta.message ?? "No message.")")
        }

        return envelope.ocs.data.map { User(id: $0.id, displayName: $0.label) }
    }

    ///
    /// Start a one-to-one Nextcloud Talk conversation with the given user, or find the one which already exists.
    ///
    /// The server keeps a single one-to-one conversation per pair of users and answers with that one when it exists, so calling this repeatedly is safe and is the way to find the conversation with a person before ``sendMessage(_:toConversation:)`` or ``sendFile(_:toConversation:caption:)`` is used, for example in a single action which sends something to a person.
    /// Find the identifier of the user with ``searchUsers(_:)``.
    ///
    /// Group conversations are deliberately not offered: a client sending something to a person needs the one-to-one conversation, while naming and populating a group is the work of a Talk client.
    ///
    /// Credentials are required, and the same availability considerations as for ``conversations()`` apply.
    ///
    /// - Parameters:
    ///     - userId: The identifier of the other user, which is neither their display name nor necessarily the name they log in with, see ``User/id``.
    ///
    /// - Returns: The conversation, whose ``Conversation/token`` addresses it in every further request and whose ``Conversation/type`` is ``ConversationType/oneToOne``.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when no such user exists or the Talk app is not available on the server. The server answers `404` for both, so they are deliberately not told apart.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response, such as `403` when the account names itself, when the server's sharing settings do not let it find the other user, or when the account may not use Talk.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server answers with something other than a conversation.
    ///     - Any other error that might occur during creation.
    ///
    public func createConversation(with userId: String) async throws -> Conversation {
        try requireCredentials()
        logger.debug("Starting a Talk conversation with \(userId)...")

        // A room type of 1 is a one-to-one conversation, for which the server takes the other user from `invite` and ignores a name.
        let request = try makeOCSRequest(for: "apps/spreed/api/v4/room", method: .post, jsonBody: ConversationCreationRequest(roomType: 1, invite: userId))
        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        // The server answers with `200` for the conversation which already existed and with `201` for one it created, and both carry the conversation.
        guard response.status == .ok || response.status == .created else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        let envelope: ConversationResponse

        do {
            envelope = try jsonDecoder.decode(ConversationResponse.self, from: data)
        } catch {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not answer with the conversation: \(error)")
        }

        guard envelope.ocs.meta.status == "ok" else {
            throw RainmakerError.responseDecodingFailed(reason: "OCS request failed (\(envelope.ocs.meta.statuscode)): \(envelope.ocs.meta.message ?? "No message.")")
        }

        return envelope.ocs.data
    }

    ///
    /// Send a chat message into a Nextcloud Talk conversation as the authenticated user.
    ///
    /// The message is sent as given. Talk clients render Markdown and show previews of links, so text or an address shared from another app needs no preparation, while mentions require the server's own syntax and are not added here.
    /// The server refuses a message longer than 32000 characters.
    ///
    /// This is a single request without any state, and cancelling the calling task cancels it. A message which reached the server before the cancellation is sent all the same.
    ///
    /// - Parameters:
    ///     - message: The text to send.
    ///     - token: The ``Conversation/token`` of the conversation to send to, as listed by ``conversations()`` or returned by ``createConversation(with:)``.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/readOnly`` when the conversation is read-only or the account may not chat in it, such as the ``ConversationType/changelog`` conversation.
    ///     - ``RainmakerError/notFound`` when no such conversation exists, the account does not take part in it, or the Talk app is not available on the server. The server answers `404` in all of those cases, so they are deliberately not told apart.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response, such as `412` while the conversation's lobby keeps the account out or `413` for a message which is too long.
    ///     - Any other error that might occur during sending.
    ///
    public func sendMessage(_ message: String, toConversation token: String) async throws {
        try requireCredentials()
        logger.debug("Sending a message to Talk conversation \(token)...")

        let request = try makeOCSRequest(for: "apps/spreed/api/v1/chat/\(token)", method: .post, jsonBody: ChatMessageRequest(message: message))
        let (_, urlResponse) = try await session.data(for: request)

        // The server answers with the message as it stored it, which nothing here needs, so only the status is looked at.
        try validateChatResponse(urlResponse, expecting: .created)
    }

    ///
    /// Send a local file into a Nextcloud Talk conversation as the authenticated user, optionally with a caption.
    ///
    /// The file is uploaded into a private draft folder in the account's files first, which nobody else sees.
    /// Talk then moves it into a folder it shares with the conversation and posts a message the other participants can open the file from.
    /// The file stays in the account's files and counts towards its quota.
    /// The server keeps the name of the file and appends a number to it when the shared folder already holds one of the same name.
    ///
    /// This requires Talk 24 or later with its folders per conversation enabled, which ``Talk/storesAttachmentsPerConversation`` tells in advance, e.g. `try await capabilities().get(Talk.self)?.storesAttachmentsPerConversation == true`. Older releases only offer an earlier way of sending a file, which this method deliberately does not fall back to.
    ///
    /// A conversation federated from another server cannot receive files this way, which the account's server answers with `406`.
    ///
    /// Three steps run in turn within the calling task: a request which asks the server for the draft folder, the upload of the file into it, and a request which makes the server move the file into the shared folder and post the message.
    ///
    /// When posting the message fails or the sending is cancelled, the file is deleted from the draft folder again, which moves it to the trash bin.
    /// A file the server has already moved by then stays in the shared folder, without a message when posting failed after the move.
    /// After any other failure of the upload, the file can stay in the draft folder until the same file is sent again.
    ///
    /// Posting fails after the move when a caption makes the stored message exceed 32000 characters.
    /// The server counts them after escaping the caption, which turns every character beyond plain ASCII into six characters or more, so a caption should stay well below that limit.
    ///
    /// A cancelled sending ends once the file is deleted from the draft folder, at the latest after ten seconds, or after twenty for a file sent in chunks.
    /// A message which reached the server before the cancellation can be posted all the same, and a file the server is still storing at that moment can stay in the draft folder.
    ///
    /// The name of the file in the draft folder is derived from the conversation, the file name, the size and the modification date.
    /// Sending the same file again after a failure therefore reuses or replaces the draft left behind rather than adding another one.
    /// Two sends of the same file into the same conversation at the same time share one draft, so one or both of them can fail, for example with ``RainmakerError/notFound``, ``RainmakerError/destinationChanged(_:)`` or ``RainmakerError/unexpectedStatus(code:)`` with `423`.
    ///
    /// A file larger than ``defaultChunkSize`` is uploaded in chunks, exactly as ``upload(_:to:force:chunkSize:)`` does.
    ///
    /// - Parameters:
    ///     - source: The local file to send, whose last path component becomes the name of the file on the server.
    ///     - token: The ``Conversation/token`` of the conversation to send to, as listed by ``conversations()`` or returned by ``createConversation(with:)``.
    ///     - caption: A text the message shows together with the file, or `nil` for none, which has to stay well below the 32000 characters a message may have.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when `source` is not a file, when no such conversation exists or the account does not take part in it, when the Talk app is not available on the server, or when its release is older than Talk 24. The server answers `404` in all of the latter cases, so they are deliberately not told apart.
    ///     - ``RainmakerError/readOnly`` when the conversation is read-only or the account may not chat in it.
    ///     - ``RainmakerError/insufficientStorage`` when the account's quota does not leave room for the file.
    ///     - ``RainmakerError/sourceChanged(_:)`` when the file changes while it is uploaded in chunks.
    ///     - ``RainmakerError/destinationChanged(_:)`` when the same file is sent into the same conversation at the same time.
    ///     - `CocoaError` with the code `fileReadUnknown` when the file cannot be opened, or when `source` is a pipe, a socket or a device.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response, such as `501` when an administrator turned off the folders per conversation, `412` while the conversation's lobby keeps the account out, or `406` for a federated conversation.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server does not answer with the draft folder.
    ///     - Any other error that might occur during the upload or the sending.
    ///
    public func sendFile(_ source: URL, toConversation token: String, caption: String? = nil) async throws {
        try requireCredentials()
        logger.debug("Sending \"\(source.compatibilityPath(percentEncoded: false))\" to Talk conversation \(token)...")

        var isDirectory: ObjCBool = false

        guard fileManager.fileExists(atPath: source.compatibilityPath(percentEncoded: false), isDirectory: &isDirectory), isDirectory.boolValue == false else {
            throw RainmakerError.notFound
        }

        let folderRequest = try makeOCSRequest(for: "apps/spreed/api/v1/chat/\(token)/attachment/folder", method: .post)
        let (folderData, folderResponse) = try await session.data(for: folderRequest)
        try validateChatResponse(folderResponse, expecting: .ok)

        let folder: String

        do {
            folder = try jsonDecoder.decode(AttachmentFolderResponse.self, from: folderData).ocs.data.folder
        } catch {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not answer with the draft folder of the conversation.")
        }

        let attributes = try fileManager.attributesOfItem(atPath: source.compatibilityPath(percentEncoded: false))
        let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        let fileName = source.lastPathComponent

        // The draft name only has to be unique within the draft folder. Deriving it from the file rather than drawing it at random makes a retry of the same file overwrite its earlier draft instead of piling up copies, and keeps the requests of a recording replayable. The extension is kept because the server derives the type of the file from it.
        let draftName = Self.draftName(for: "\(token)/\(fileName)", size: size, modification: attributes[.modificationDate] as? Date)
        let draftPath = source.pathExtension.isEmpty ? "\(folder)/\(draftName)" : "\(folder)/\(draftName).\(source.pathExtension)"

        do {
            try await uploadFile(source, to: "/\(draftPath)", force: true, chunkSize: Self.defaultChunkSize)
        } catch RainmakerError.unexpectedStatus(code: HTTPStatus.insufficientStorage.rawValue) {
            // The upload reports an exhausted quota as a plain status, which would make the same condition surface differently depending on the step it hit.
            throw RainmakerError.insufficientStorage
        } catch where Task.isCancelled {
            // The file can have arrived all the same. After any other failure the draft is left alone, because another send of the same file may be using it.
            await cleanUp { try await self.delete("/\(draftPath)") }
            throw error
        }

        let talkMetaData = try caption.map { try String(decoding: jsonEncoder.encode(["caption": $0]), as: UTF8.self) }
        let attachment = ChatAttachmentRequest(filePath: draftPath, fileName: fileName, referenceId: UUID().uuidString, talkMetaData: talkMetaData)

        do {
            let request = try makeOCSRequest(for: "apps/spreed/api/v1/chat/\(token)/attachment", method: .post, jsonBody: attachment)
            let (_, urlResponse) = try await session.data(for: request)
            try validateChatResponse(urlResponse, expecting: .ok)
        } catch {
            // Only the account sees the draft folder, so a file left there is clutter rather than a leak, which is why a failure to delete it is not reported over the error which matters.
            await cleanUp { try await self.delete("/\(draftPath)") }
            throw error
        }
    }

    ///
    /// Retrieve the avatar of a single Nextcloud user.
    ///
    /// The server always answers with an image for a user it knows, drawing one from their initials when they uploaded none, so an empty result is not how an absent picture is reported — ``UserAvatar/isCustom`` is. A client with a monogram of its own must consult it, or it will show the server's placeholder in place of its own.
    ///
    /// Only two sizes exist, which is what ``AvatarSize`` models: the endpoint rounds any other value to one of them and logs the request as deprecated.
    ///
    /// Each call bypasses the local HTTP cache, because the server permits caching these responses for a day even when the picture changes sooner. Cache the returned image between displays and refresh it on a bounded lifetime, keying entries by server, account, user, size and appearance, because a user can limit who sees their picture. The endpoint publishes no version marker for an avatar, so there is nothing cheaper to compare against.
    ///
    /// This is a front page route rather than an OCS or app one, and the server marks it as public. Credentials are required here regardless: an instance may be configured to refuse anonymous requests outright, and asking as the signed-in account is what makes the call behave the same on every instance rather than only on the permissive ones.
    ///
    /// - Parameters:
    ///     - userId: The identifier of the user to retrieve the avatar of, which is neither their display name nor necessarily the name they log in with. For the authenticated account it is the ``User/id`` returned by ``currentUser()``, not ``user`` or ``LoginResult/name``.
    ///     - size: Which of the two served sizes to ask for. Defaults to ``AvatarSize/small``.
    ///     - darkTheme: Whether to retrieve the variant meant for a dark appearance. Defaults to `false`.
    ///
    /// - Returns: The image bytes together with their MIME type and whether the user chose the picture themselves.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when no such user exists or the server refused to resolve one. The server answers `404` for both, so they are deliberately not told apart. From Nextcloud 33.0.12, 34.0.7 and 35.0.4 on, the server answers with a generated picture for a user it does not know, so a picture does not prove that a user exists.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server does not state the type of the image it sent.
    ///     - Any other error that might occur during retrieval.
    ///
    public func userAvatar(_ userId: String, size: AvatarSize = .small, darkTheme: Bool = false) async throws -> UserAvatar {
        try requireCredentials()
        logger.debug("Fetching the avatar of user \(userId)...")

        // The dark variant has a sub-route of its own, exactly as the Talk conversation avatar does, and is preferred for the same reason: a path tells the two responses apart wherever requests are keyed by their URL.
        // The path names `index.php`, because a server which does not rewrite addresses offers the route only below it.
        var path = "index.php/avatar/\(userId)/\(size.rawValue)"

        if darkTheme {
            path += "/dark"
        }

        var request = makeRequest(for: address.appendingCompatibility(path: path, directoryHint: .notDirectory), method: .get)

        // The server caches these responses for a day. The caller decides when to refresh an image, so do not reuse an older response from URLSession's cache.
        request.cachePolicy = .reloadIgnoringLocalCacheData

        // The response is an image rather than a JSON payload, so the type every other request announces would be a lie.
        request.setValue("*/*", forHTTPHeaderField: "Accept")

        // This route is not served through OCS, so credentials are attached here rather than by a request builder which does it on the caller's behalf.
        addCredentials(to: &request)

        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // The endpoint answers the same way for a user which does not exist and one the server declined to resolve, so both surface as a not found error.
        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        // Without a stated type the bytes cannot be turned into an image, and guessing would be worse than reporting the gap.
        guard let contentType = response.value(forHTTPHeaderField: "Content-Type") else {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not state the type of the user avatar it sent.")
        }

        // An absent marker is read as a generated avatar, which is the safe direction: a client drawing its own monogram then draws it, rather than presenting the server's placeholder as somebody's photograph.
        let isCustom = response.value(forHTTPHeaderField: "X-NC-IsCustomAvatar") == "1"

        return UserAvatar(data: data, contentType: contentType, isCustom: isCustom)
    }

    ///
    /// List the collectives the authenticated user is a member of.
    ///
    /// Collectives are the shared, Markdown-based wikis of the [Collectives](https://apps.nextcloud.com/apps/collectives) app which, like the notes app, is not part of a Nextcloud installation and has to be installed separately.
    ///
    /// Unlike every other app this library covers, the Collectives app advertises no capability at all, so its availability cannot be checked through ``capabilities()`` the way ``notes()`` can be checked with the ``Notes`` capability or ``activities(filter:since:limit:sort:previews:objectType:objectId:)`` with the ``Activity`` one. When the app is absent the underlying OCS route does not exist and this call throws ``RainmakerError/notFound``. A client which wants to know in advance can call ``navigation()`` and look for the entry whose ``NavigationItem/id`` is `"collectives"`, which the server advertises exactly while the app is enabled for the user.
    ///
    /// Credentials are required: collectives are user-scoped and the underlying OCS endpoint rejects unauthenticated requests.
    ///
    /// - Returns: The collectives in the order returned by the server. Trashed collectives are not included, as the server lists those through a separate endpoint which is out of scope.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when the collectives app is not available on the server.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response, such as `412` when the app is installed but not enabled for this user.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the answer is not what Nextcloud sends, such as the page of a login portal.
    ///     - Any other error that might occur during retrieval.
    ///
    public func collectives() async throws -> [Collective] {
        try requireCredentials()
        logger.debug("Fetching collectives...")

        let request = try makeOCSRequest(for: "apps/collectives/api/v1.0/collectives", method: .get)
        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // The endpoint only exists while the collectives app is installed and enabled, so its absence surfaces as a not found error.
        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        let envelope = try decodePayload(CollectivesResponse.self, from: data, describing: "a list of collectives")

        guard envelope.ocs.meta.status == "ok" else {
            throw RainmakerError.responseDecodingFailed(reason: "OCS request failed (\(envelope.ocs.meta.statuscode)): \(envelope.ocs.meta.message ?? "No message.")")
        }

        return envelope.ocs.data.collectives
    }

    ///
    /// List the metadata of the pages within a single collective.
    ///
    /// The server returns the whole page hierarchy of the collective at once, flat and fully recursive, so this is a single request no matter how deeply the pages are nested. The hierarchy is passed on unchanged and in the server's order rather than assembled into a tree; it is reconstructed from ``CollectivePage/parentId``, and the page at the root is the one whose ``CollectivePage/isLandingPage`` is `true`.
    ///
    /// This returns page metadata only. The Markdown content of a page lives in a file in the collective's folder, named by ``CollectivePage/fileName`` and ``CollectivePage/filePath``, and retrieving it is out of scope.
    ///
    /// Credentials are required, and the same availability considerations as for ``collectives()`` apply.
    ///
    /// - Parameters:
    ///     - collectiveId: The identifier of the collective to list the pages of, as exposed by ``Collective/id``.
    ///
    /// - Returns: The pages in the order returned by the server, flat and including the page at the root of the collective. Trashed pages are not included.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when no such collective exists, it is not accessible to the authenticated user, or the collectives app is not available on the server. The server answers `404` in all of those cases, so they are deliberately not told apart.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the answer is not what Nextcloud sends, such as the page of a login portal.
    ///     - Any other error that might occur during retrieval.
    ///
    public func pages(inCollective collectiveId: Int) async throws -> [CollectivePage] {
        try requireCredentials()
        logger.debug("Fetching pages of collective \(collectiveId)...")

        let request = try makeOCSRequest(for: "apps/collectives/api/v1.0/collectives/\(collectiveId)/pages", method: .get)
        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // The endpoint only exists while the collectives app is installed and enabled, and the server answers the same way for a collective which does not exist or which this account cannot reach, so all of those surface as a not found error.
        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        let envelope = try decodePayload(PagesResponse.self, from: data, describing: "a list of pages")

        guard envelope.ocs.meta.status == "ok" else {
            throw RainmakerError.responseDecodingFailed(reason: "OCS request failed (\(envelope.ocs.meta.statuscode)): \(envelope.ocs.meta.message ?? "No message.")")
        }

        return envelope.ocs.data.pages
    }

    ///
    /// Retrieve one page of the activity stream the server records for the authenticated user.
    ///
    /// Activities are what the server logs about everything happening in an account: files being created, changed and shared, calendar events being scheduled, security relevant events and whatever else an installed app contributes. They are provided by the server's bundled activity app, which is not necessarily installed or enabled. Whether it is available can be checked in advance via the ``Activity`` capability, e.g. `try await capabilities().contains(Activity.self)`. When the app is unavailable the underlying endpoint does not exist and this call throws ``RainmakerError/notFound``.
    ///
    /// The server never returns the whole stream at once, so this returns a single ``ActivityPage`` and leaves paging to the caller: request the next page by passing the previous page's ``ActivityPage/lastGiven`` as `since`, or its highest ``ActivityItem/id`` with ``ActivitySort/oldestFirst``, until a page comes back with no ``ActivityPage/items``. Detecting whether anything new happened instead is a matter of comparing ``ActivityPage/firstKnown`` against the value remembered from an earlier call, which is how this pairs with ``ServerEvent/activities``.
    ///
    /// Narrowing the stream down to a single object with `objectType` and `objectId` has a side effect: from Nextcloud 32.0.10, 33.0.4 and 34.0.0 on, the server marks the notifications about the returned activities as processed, so ``notifications()`` does not return them afterwards.
    ///
    /// Credentials are required: activities are user-scoped and the underlying OCS endpoint rejects unauthenticated requests.
    ///
    /// - Parameters:
    ///     - filter: The subset of the stream to retrieve. Beyond ``ActivityFilter/all``, ``ActivityFilter/own`` and ``ActivityFilter/others`` a server offers further, app-provided filters which can be discovered through ``activityFilters()``. Defaults to ``ActivityFilter/all``.
    ///     - since: The identifier of the activity to continue after, exclusively. Defaults to `0`, which starts at the beginning of the requested sort order.
    ///     - limit: How many activities to retrieve at most. Values are clamped to `1 ... 200`: the server caps the page size at two hundred regardless of what is asked for, and rejects a page size of zero or below with an internal error. Defaults to `50`, matching the server's own default.
    ///     - sort: The direction to walk the stream in. Defaults to ``ActivitySort/newestFirst``.
    ///     - previews: Whether to include the thumbnails of referenced files in ``ActivityItem/previews``. Defaults to `false`, matching the server's own default.
    ///     - objectType: The type of a single object to narrow the stream down to, e.g. `"files"`. Only effective together with `objectId`, and passing both selects ``ActivityFilter/object`` regardless of `filter`. Defaults to `nil`.
    ///     - objectId: The identifier of a single object to narrow the stream down to. Only effective together with `objectType`. Defaults to `nil`.
    ///
    /// - Returns: One page of activities in the order returned by the server, together with the cursors needed to continue.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when the activity app is not available on the server or the requested filter does not exist.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response, such as `401` when the server rejects the credentials.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the answer is not what Nextcloud sends, such as the page of a login portal.
    ///     - Any other error that might occur during retrieval.
    ///
    public func activities(filter: String = ActivityFilter.all, since: Int = 0, limit: Int = 50, sort: ActivitySort = .newestFirst, previews: Bool = false, objectType: String? = nil, objectId: String? = nil) async throws -> ActivityPage {
        try requireCredentials()
        logger.debug("Fetching user activities...")

        var effectiveFilter = filter
        var objectQueryItems = [URLQueryItem]()

        // Narrowing the stream down to a single object is a filter of its own on the server, so naming the object implies that filter and the caller does not have to know about it.
        if let objectType, let objectId {
            effectiveFilter = ActivityFilter.object
            objectQueryItems = [URLQueryItem(name: "object_type", value: objectType), URLQueryItem(name: "object_id", value: objectId)]
        }

        // The server answers with an internal error rather than with a validation error when the page size is out of range, so it is kept within the accepted bounds here.
        let effectiveLimit = min(max(limit, Server.activityLimits.lowerBound), Server.activityLimits.upperBound)

        var queryItems = [
            URLQueryItem(name: "since", value: String(since)),
            URLQueryItem(name: "limit", value: String(effectiveLimit)),
            URLQueryItem(name: "sort", value: sort.rawValue),
        ]

        if previews {
            queryItems.append(URLQueryItem(name: "previews", value: "true"))
        }

        queryItems.append(contentsOf: objectQueryItems)

        let request = try makeOCSRequest(for: "apps/activity/api/v2/activity/\(effectiveFilter)", method: .get, queryItems: queryItems)
        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        let firstKnown = response.value(forHTTPHeaderField: "X-Activity-First-Known").flatMap { Int($0) }
        let lastGiven = response.value(forHTTPHeaderField: "X-Activity-Last-Given").flatMap { Int($0) }

        // An empty result carries no body to decode, so it becomes an empty page rather than an error. The server reports the end of the stream as not modified, and its endpoint also declares a no content answer for an account with no activity settings enabled, which activity app 7.0.0 has no reachable path to but which is handled here all the same.
        if response.status == .notModified || response.status == .noContent {
            return ActivityPage(items: [], firstKnown: firstKnown, lastGiven: lastGiven)
        }

        // The endpoint only exists while the activity app is installed and enabled, so its absence surfaces as a not found error. An unknown filter is reported the same way.
        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        let envelope = try decodePayload(ActivityResponse.self, from: data, describing: "a list of activities")

        guard envelope.ocs.meta.status == "ok" else {
            throw RainmakerError.responseDecodingFailed(reason: "OCS request failed (\(envelope.ocs.meta.statuscode)): \(envelope.ocs.meta.message ?? "No message.")")
        }

        return ActivityPage(items: envelope.ocs.data, firstKnown: firstKnown, lastGiven: lastGiven)
    }

    ///
    /// List the filters the server offers to narrow the activity stream down with.
    ///
    /// Filters are contributed by the server and its installed apps rather than being a fixed list, so this is how the identifiers accepted by the `filter` argument of ``activities(filter:since:limit:sort:previews:objectType:objectId:)`` beyond the well-known ones declared on ``ActivityFilter`` are discovered. Whether the server supports this is advertised under the ``Activity`` capability's `"filters-api"` entry.
    ///
    /// Credentials are required: the underlying OCS endpoint rejects unauthenticated requests.
    ///
    /// - Returns: The available filters in the order returned by the server.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when the activity app is not available on the server.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response, such as `401` when the server rejects the credentials.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the answer is not what Nextcloud sends, such as the page of a login portal.
    ///     - Any other error that might occur during retrieval.
    ///
    public func activityFilters() async throws -> [ActivityFilter] {
        try requireCredentials()
        logger.debug("Fetching activity filters...")

        let request = try makeOCSRequest(for: "apps/activity/api/v2/activity/filters", method: .get)
        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        // The endpoint only exists while the activity app is installed and enabled, so its absence surfaces as a not found error.
        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        let envelope = try decodePayload(ActivityFiltersResponse.self, from: data, describing: "a list of activity filters")

        guard envelope.ocs.meta.status == "ok" else {
            throw RainmakerError.responseDecodingFailed(reason: "OCS request failed (\(envelope.ocs.meta.statuscode)): \(envelope.ocs.meta.message ?? "No message.")")
        }

        return envelope.ocs.data
    }

    ///
    /// Set up a URL request specifically for Nextcloud OCS API interaction.
    ///
    /// Credentials are optional for this call.
    ///
    /// `queryItems` defaults to an empty array, so endpoints which are parameterized through the path alone are requested without naming it. Passing an empty array produces exactly the URL a call without any query would.
    ///
    /// The names and values of `queryItems` are passed without any percent-encoding and reach the server exactly as given. Every character a query may not contain, such as `#`, is percent-encoded, and so are `+`, `&` and `=`, which a query may contain but which the server would read as a space or as delimiters, so that a value such as the file name `a+b.png` does not arrive as `a b.png`.
    ///
    /// - Parameters:
    ///     - path: The path relative to the OCS root, e.g. `"apps/activity/api/v2/activity/all"`.
    ///     - method: The HTTP method to use.
    ///     - queryItems: The query parameters to append, in the order they should appear.
    ///
    public func makeOCSRequest(for path: String, method: Method, queryItems: [URLQueryItem] = []) throws -> URLRequest {
        let url = OCSAddress.appendingCompatibility(path: path, directoryHint: .inferFromPath)
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)

        // The query is only assigned when there is one so that a request without query parameters produces a bare URL rather than one with a trailing question mark.
        // Characters which are legal in a query but which the server reads as delimiters or as a space, such as `+`, are percent-encoded as well, so every value reaches the server as given.
        if queryItems.isEmpty == false {
            components?.setEncodedQueryItems(queryItems)
        }

        var request = makeRequest(for: components?.url ?? url, method: method)
        request.setValue("true", forHTTPHeaderField: "OCS-APIRequest")

        addCredentials(to: &request)

        return request
    }

    ///
    /// Set up a URL request specifically for the REST API of a server app which is not reachable through OCS.
    ///
    /// Apps commonly expose their own endpoints below `/index.php/apps/`, outside both the OCS root ``makeOCSRequest(for:method:queryItems:)`` targets and the WebDAV roots ``makeWebDAVRequest(for:method:)`` targets. The notes app is one of them, and this is what ``notes()`` is built on.
    ///
    /// Credentials are optional for this call, matching ``makeOCSRequest(for:method:queryItems:)``, because whether an app route requires them is up to the app. No `OCS-APIRequest` header is set, as the request does not go through OCS.
    ///
    /// `queryItems` defaults to an empty array, so endpoints which are parameterized through the path alone are requested without naming it. Passing an empty array produces exactly the URL a call without any query would.
    ///
    /// The names and values of `queryItems` are passed without any percent-encoding and reach the server exactly as given. Every character a query may not contain, such as `#`, is percent-encoded, and so are `+`, `&` and `=`, which a query may contain but which the server would read as a space or as delimiters, so that a value such as the file name `a+b.png` does not arrive as `a b.png`.
    ///
    /// - Parameters:
    ///     - path: The path relative to the apps root (see ``Server/appsAddress``), e.g. `"notes/api/v1/notes"`.
    ///     - method: The HTTP method to use.
    ///     - queryItems: The query parameters to append, in the order they should appear.
    ///
    public func makeAppRequest(for path: String, method: Method, queryItems: [URLQueryItem] = []) throws -> URLRequest {
        let url = appsAddress.appendingCompatibility(path: path, directoryHint: .inferFromPath)
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)

        // The query is only assigned when there is one so that a request without query parameters produces a bare URL rather than one with a trailing question mark.
        // Characters which are legal in a query but which the server reads as delimiters or as a space, such as `+`, are percent-encoded as well, so every value reaches the server as given.
        if queryItems.isEmpty == false {
            components?.setEncodedQueryItems(queryItems)
        }

        var request = makeRequest(for: components?.url ?? url, method: method)

        addCredentials(to: &request)

        return request
    }

    ///
    /// Set up a URL request specifically for WebDAV interaction.
    ///
    /// The given `path` is resolved relative to the account's WebDAV files root (see ``Server/webDAVAddress``, e.g. `"/remote.php/dav/files/<userId>"`).
    ///
    /// Unlike ``makeOCSRequest(for:method:queryItems:)``, credentials are required for this call.
    ///
    /// - Throws: ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///
    public func makeWebDAVRequest(for path: String, method: Method) throws -> URLRequest {
        try makeWebDAVRequest(for: webDAVAddress.appendingCompatibility(path: path, directoryHint: .inferFromPath), method: method)
    }

    ///
    /// Check once whether the user completed a login flow begun with ``login()``, and fetch its result if so.
    ///
    /// Call this repeatedly, for example every second, until it returns a ``LoginResult`` or the caller gives up.
    /// The server answers a flow the user has not completed yet with the status `404` and an empty JSON array, for which this returns `nil` rather than throwing, so that a caller can tell a pending flow from a real failure.
    /// A caller which treats every thrown error as pending, as a `try?` does, keeps polling a server which is unreachable or which rejects the request until it gives up, and never shows the user why.
    ///
    /// The server cannot tell a pending flow from one it does not know, so it answers a flow which expired, whose token is wrong or whose result was already fetched exactly like a pending one, and this returns `nil` for those as well.
    /// The server forgets a flow 20 minutes after ``login()`` began it, and hands out its result only once, so a caller should bound its polling by such a time and stop polling after the first result.
    ///
    /// This is a single request which needs no credentials and runs within the calling task, so cancelling that task cancels it.
    ///
    /// - Parameters:
    ///     - flow: The login flow as returned by ``login()``, of which only ``LoginFlow/endpoint`` and ``LoginFlow/token`` are used.
    ///
    /// - Returns: The credentials the user granted, or `nil` while the flow is pending.
    ///
    /// - Throws:
    ///     - ``RainmakerError/notFound`` when the server answers with the status `404` but without the empty JSON array, which means the endpoint does not exist rather than that the flow is pending.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other status than `200` and `404`.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server answers with the status `200` but without the credentials.
    ///
    public func poll(_ flow: LoginFlow) async throws -> LoginResult? {
        let (data, urlResponse) = try await send(token: flow.token, to: flow.endpoint)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        if response.status == .notFound {
            guard isEmptyArray(data) else {
                throw RainmakerError.notFound
            }

            return nil
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        let dataTransferObject: LoginResultResponse

        do {
            dataTransferObject = try jsonDecoder.decode(LoginResultResponse.self, from: data)
        } catch {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not answer with the result of the login flow.")
        }

        return LoginResult(name: dataTransferObject.loginName, password: dataTransferObject.appPassword, server: dataTransferObject.server)
    }

    ///
    /// Send a request whose body carries only a token, shared by ``poll(_:)``, ``isWipeRequested()`` and ``confirmWipe()``.
    ///
    /// The token is sent as a form field, percent-encoded like a query item through `URLComponents.setEncodedQueryItems(_:)`, because the server reads the body as `application/x-www-form-urlencoded`.
    /// The tokens the server hands out consist of letters, digits and hyphens only, so the encoding does not change them.
    ///
    private func send(token: String, to endpoint: URL) async throws -> (Data, URLResponse) {
        logger.debug("Sending a token to \(endpoint.absoluteString)")

        var form = URLComponents()
        form.setEncodedQueryItems([URLQueryItem(name: "token", value: token)])

        var request = makeRequest(for: endpoint, method: .post)
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data((form.percentEncodedQuery ?? "").utf8)

        return try await session.data(for: request)
    }

    ///
    /// Poll a login flow until the user grants it or the deadline elapses, and return the granted credentials.
    ///
    /// This is the shared polling loop every client needs for [login flow v2](https://docs.nextcloud.com/server/latest/developer_manual/client_apis/LoginFlow/index.html), so that no client keeps its own copy of it: ``login()`` begins a flow, the client presents ``LoginFlow/entry`` to the user, and this method polls ``poll(_:)`` until the user grants access.
    /// The server answers a pending flow with `404` and an empty JSON array, which ``poll(_:)`` returns `nil` for, so the loop polls again after `interval`.
    /// The server forgets a flow 20 minutes after ``login()`` began it, so the default `deadline` matches that lifetime; a client which wants to give up earlier passes a shorter one.
    ///
    /// The user can take minutes, during which the device sleeps or changes its network, the system suspends the app, or the server restarts.
    /// Once the server answered a poll, an error from ``poll(_:)`` is therefore treated like a pending flow, while an error of the first poll is thrown at once, because then the server cannot be reached at all.
    /// The loop cannot notice that the flow expired early, was declined or lost its result with a connection, because the server answers all of that like a pending flow, so a client should let the user cancel and begin again at any time.
    ///
    /// The loop keeps no state on the ``Server``: everything lives in the local scope of this one async call, so the ``Server`` stays stateless.
    /// Cancelling the calling task cancels the loop, whether it is waiting for a request or sleeping between two polls.
    ///
    /// - Parameters:
    ///     - flow: The login flow as returned by ``login()``.
    ///     - interval: The time in seconds to wait between two polls. Defaults to one second.
    ///     - deadline: The time in seconds after which the loop gives up and throws ``RainmakerError/loginFlowTimedOut``, which includes the time the device sleeps. The flow is always polled once more after it elapsed. Defaults to 20 minutes, the lifetime of a flow on the server.
    ///
    /// - Returns: The credentials the user granted.
    ///
    /// - Throws:
    ///     - ``RainmakerError/loginFlowTimedOut`` when the deadline elapses before the user grants the flow.
    ///     - Any error ``poll(_:)`` throws before the server answered a poll for the first time.
    ///     - `URLError` with the code `cancelled` when the calling task is cancelled during a request, or `CancellationError` when it is cancelled between two polls.
    ///
    public func awaitGrant(of flow: LoginFlow, interval: TimeInterval = 1, deadline: TimeInterval = 1200) async throws -> LoginResult {
        ///
        /// The seconds of a clock which a change of the time on the device does not affect and which, unlike the system uptime, runs on while the device sleeps, as the lifetime of the flow does.
        ///
        func now() -> TimeInterval {
            TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000
        }

        let end = now() + deadline
        var hasAnswered = false

        while true {
            let isLastPoll = now() >= end

            do {
                if let result = try await poll(flow) {
                    return result
                }

                hasAnswered = true
            } catch where hasAnswered && Task.isCancelled == false {
                logger.debug("Polling the login flow failed and is repeated: \(error)")
            }

            guard isLastPoll == false else {
                throw RainmakerError.loginFlowTimedOut
            }

            try await Task.sleep(nanoseconds: UInt64(max(interval, 0) * 1_000_000_000))
        }
    }

    ///
    /// Exchange the one-time token this ``Server`` authenticates with for a permanent app password.
    ///
    /// This is the second step of a login through a QR code of the web interface which holds a one-time token instead of an app password.
    /// The text of such a code starts with `nc://onetime-login/`. One which starts with `nc://login/` holds a permanent app password, which needs no exchange and which the server refuses here.
    /// The client creates a ``Server`` whose ``user`` is the login name and whose ``password`` is the one-time token from the scanned code, and calls this method once to get the permanent app password.
    /// The token is single-use and lives at least 120 seconds, so the exchange must happen exactly once and soon after the code was scanned; the one-time token is discarded afterwards and never stored.
    /// Any other request with the token uses it up as well, so a client calls ``capabilities()`` on a ``Server`` without credentials before the exchange, never on this one.
    /// An answer which gets lost on its way uses the token up as well, so the user needs a new code then.
    ///
    /// This is a single request which runs within the calling task, so cancelling that task cancels it.
    ///
    /// - Returns: The permanent app password, which a ``Server`` authenticating as the account is created with together with the login name.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/oneTimeTokenRejected`` when the server answers `401`, which it does for a token which expired, was already exchanged, is invalid or belongs to another login name, or `403`, which it does for an app password or the password of the account. Nextcloud 33.0.0 to 33.0.6, 34.0.0 and 34.0.1 also reject every account with two-factor authentication.
    ///     - ``RainmakerError/notFound`` when the server answers `404`, which means the endpoint does not exist, because the server is older than Nextcloud 33 or the address does not point to a Nextcloud server.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other status than `200`, `401`, `403` and `404`, such as `429` after several rejected tokens from the same address.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server answers with something other than an app password.
    ///
    public func exchangeOneTimeToken() async throws -> String {
        try requireCredentials()
        logger.debug("Exchanging a one-time token for an app password...")

        let request = try makeOCSRequest(for: "core/getapppassword-onetime", method: .get)
        let (data, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        if response.status == .unauthorized || response.status == .forbidden {
            throw RainmakerError.oneTimeTokenRejected
        }

        if response.status == .notFound {
            throw RainmakerError.notFound
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        let envelope: OneTimeAppPasswordResponse

        do {
            envelope = try jsonDecoder.decode(OneTimeAppPasswordResponse.self, from: data)
        } catch {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not answer with an app password.")
        }

        guard envelope.ocs.meta.status == "ok" else {
            throw RainmakerError.responseDecodingFailed(reason: "OCS request failed (\(envelope.ocs.meta.statuscode)): \(envelope.ocs.meta.message ?? "No message.")")
        }

        return envelope.ocs.data.apppassword
    }

    ///
    /// Delete the app password this ``Server`` is currently authenticating with, ending the account's session on the server side.
    ///
    /// This targets the self-service `DELETE /ocs/v2.php/core/apppassword` endpoint: the server resolves which app password to revoke from the authenticated request itself, so no identifier is passed or needed.
    /// Because ``Server/user`` and ``Server/password`` are immutable, calling this does not by itself make this ``Server`` instance unusable; it is the caller's responsibility to discard the ``Server`` (and any persisted copy of ``Server/password``) once this call returns.
    ///
    /// A `401 Unauthorized` response means that the app password was invalid already, because it was revoked elsewhere or because the server demands a wipe, see ``isWipeRequested()``. A `403 Forbidden` response means that this ``Server`` does not authenticate with an app password at all. Both, like any other non-success response, are surfaced as ``RainmakerError/unexpectedStatus(code:)`` rather than tolerated here: whether such failures should still be treated as an effective local sign-out is a decision left to the caller.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any non-success response.
    ///
    public func deleteAppPassword() async throws {
        try requireCredentials()
        logger.debug("Deleting app password...")

        let request = try makeOCSRequest(for: "core/apppassword", method: .delete)
        let (_, urlResponse) = try await session.data(for: request)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }
    }

    ///
    /// Ask whether the client has to delete everything it stored for the account, because the user or an administrator chose "Wipe device" for it on the server.
    ///
    /// Since that choice, the server refuses the app password with `401` like a revoked one, and only this request tells the two apart.
    /// A client therefore asks whenever its app password was refused, and only then, because the server allows 10 of these requests in 5 minutes.
    /// When this returns `true`, the server tells the user that the deletion has begun, so the client deletes everything right away and calls ``confirmWipe()`` afterwards.
    ///
    /// This sends ``password`` in the body rather than as credentials, which the server would refuse.
    ///
    /// - Returns: `true` only when the server demands the deletion, and `false` when it accepts the app password or does not know it any more.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no app password is set.
    ///     - ``RainmakerError/notFound`` when something other than Nextcloud answered with `404`.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other status than `200` and `404`.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the answer is not the one of Nextcloud, such as the login page of a public network, which must never cause a deletion.
    ///
    public func isWipeRequested() async throws -> Bool {
        guard let data = try await sendWipeRequest("check") else {
            return false
        }

        guard let isRequested = try? jsonDecoder.decode([String: Bool].self, from: data)["wipe"] else {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not answer whether everything has to be deleted.")
        }

        return isRequested
    }

    ///
    /// Tell the server that the client deleted everything it stored for the account, which ``isWipeRequested()`` asked for.
    ///
    /// The server then deletes the app password and tells the user that the deletion is complete.
    /// Call this only after the deletion, because the server cannot be asked again.
    ///
    /// - Returns: `true` when the server was waiting for this, and `false` when it accepts the app password or does not know it any more.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no app password is set.
    ///     - ``RainmakerError/notFound`` when something other than Nextcloud answered with `404`.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other status than `200` and `404`.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the answer is not the one of Nextcloud, such as the login page of a public network.
    ///
    @discardableResult
    public func confirmWipe() async throws -> Bool {
        guard let data = try await sendWipeRequest("success") else {
            return false
        }

        guard isEmptyArray(data) else {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not confirm that everything was deleted.")
        }

        return true
    }

    ///
    /// Send ``password`` to one of the two endpoints behind ``isWipeRequested()`` and ``confirmWipe()``, and return the body, or `nil` when the server does not demand the deletion.
    ///
    private func sendWipeRequest(_ endpoint: String) async throws -> Data? {
        guard let password else {
            throw RainmakerError.credentialsRequired
        }

        let (data, urlResponse) = try await send(token: password, to: address.appendingCompatibility(path: "index.php/core/wipe/\(endpoint)", directoryHint: .notDirectory))

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        if response.status == .notFound {
            guard isEmptyArray(data) else {
                throw RainmakerError.notFound
            }

            return nil
        }

        guard response.status == .ok else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        return data
    }

    ///
    /// Whether `data` is the empty JSON array which Nextcloud answers with when there is nothing to say, as opposed to the page of something else.
    ///
    private func isEmptyArray(_ data: Data) -> Bool {
        (try? jsonDecoder.decode([String].self, from: data)) == []
    }
}
