// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// The files of an account on a WebDAV server in memory, which carries out every change it confirms.
///
/// A test hands ``answer(to:)`` to a ``MockRequesting`` as its responder and can then check what a transfer left on the server, not only which requests it sent.
/// The answers are those of Nextcloud where the transfers of ``Server`` depend on them: `405` for a folder which exists already, `409` for a missing parent and for a file in the place of a folder, and `412` for a file which must not be replaced, or not any more because it changed or is gone.
///
final class MemoryWebDAV: @unchecked Sendable {
    ///
    /// The names of a path in bytes, which is how a server cuts and compares them, while a `String` hides a slash before a combining mark and is equal to one which composes its letters differently.
    ///
    private typealias Names = [[UInt8]]

    ///
    /// The modification date of everything a test puts on the server without giving one, which is older than any file a test writes locally.
    ///
    static let modification = Date(timeIntervalSince1970: 1_500_000_000)

    ///
    /// The items with their content, which is `nil` for a folder, by the names of their paths. The root folder has no names.
    ///
    private let items = LockedValue<[Names: (content: Data?, modification: Date)]>([[]: (nil, MemoryWebDAV.modification)])

    ///
    /// Runs before a request is answered, so that a test can change the server in the middle of a transfer as somebody else would.
    ///
    var willAnswer: (URLRequest) -> Void = { _ in }

    ///
    /// The paths of everything on the server, of which those of folders end with a slash.
    ///
    var paths: [String] {
        items.get().filter { $0.key.isEmpty == false }.map { path(of: $0.key, isDirectory: $0.value.content == nil) }.sorted()
    }

    ///
    /// Create a server which holds the items at the given paths and the folders they are in.
    ///
    /// - Parameters:
    ///     - paths: The paths of files, which all contain the text `remote`, and of folders, which end with a slash.
    ///
    init(_ paths: [String]) {
        for path in paths {
            write(path.hasSuffix("/") ? nil : "remote", to: path)
        }
    }

    ///
    /// Put a file with the given text at a path, or a folder when there is none, together with the folders it is in.
    ///
    func write(_ text: String?, to path: String, modification: Date = MemoryWebDAV.modification) {
        let names = names(of: path)

        items.withValue { items in
            for parent in names.indices.map({ Array(names[..<$0]) }) where items[parent] == nil {
                items[parent] = (nil, modification)
            }

            items[names] = (text.map { Data($0.utf8) }, modification)
        }
    }

    ///
    /// Delete the item at a path together with everything in it.
    ///
    func remove(_ path: String) {
        let names = names(of: path)
        items.withValue { items in items = items.filter { $0.key.starts(with: names) == false } }
    }

    ///
    /// The text of the file at a path, or `nil` when there is none.
    ///
    func text(at path: String) -> String? {
        items.get()[names(of: path)]?.content.map { String(decoding: $0, as: UTF8.self) }
    }

    ///
    /// Carry out a request and answer it, as the responder of a ``MockRequesting``.
    ///
    func answer(to request: URLRequest) -> (body: Data, statusCode: Int, headerFields: [String: String]?) {
        willAnswer(request)

        let names = names(of: String((request.url?.standardized.path ?? "").dropFirst("/remote.php/dav/files/admin".count)))

        return items.withValue { items in
            let item = items[names]
            let parent = items[Array(names.dropLast())]
            let hasParent = parent != nil && parent?.content == nil

            switch request.httpMethod {
                case "PROPFIND":
                    let listsContent = request.value(forHTTPHeaderField: "Depth") == "1"
                    let listed = items.filter { $0.key == names || (listsContent && $0.key.isEmpty == false && Array($0.key.dropLast()) == names) }
                    let responses = listed.map { multistatusItem("/remote.php/dav/files/admin" + path(of: $0.key, isDirectory: $0.value.content == nil), size: String($0.value.content?.count ?? 0), modification: httpDate(of: $0.value.modification), entityTag: entityTag(of: $0.value)) }
                    return item == nil ? (Data(), 404, nil) : (Data(multistatus(responses.sorted()).utf8), 207, nil)
                case "MKCOL":
                    guard item == nil, hasParent else {
                        return (Data(), item == nil ? 409 : 405, nil)
                    }

                    items[names] = (nil, Date())
                    return (Data(), 201, nil)
                case "PUT":
                    guard hasParent, item == nil || item?.content != nil else {
                        return (Data(), 409, nil)
                    }

                    let replacedTag = request.value(forHTTPHeaderField: "If-Match")

                    guard item == nil || request.value(forHTTPHeaderField: "If-None-Match") != "*", replacedTag == nil || replacedTag == item.map({ "\"\(entityTag(of: $0))\"" }) else {
                        return (Data(), 412, nil)
                    }

                    let modification = request.value(forHTTPHeaderField: "X-OC-Mtime").flatMap(TimeInterval.init).map(Date.init(timeIntervalSince1970:))
                    items[names] = (request.httpBody ?? Data(), modification ?? Date())
                    return (Data(), item == nil ? 201 : 204, nil)
                case "DELETE":
                    items = items.filter { $0.key.starts(with: names) == false }
                    return (Data(), item == nil ? 404 : 204, nil)
                default:
                    return (item?.content ?? Data(), item?.content == nil ? 404 : 200, nil)
            }
        }
    }

    ///
    /// The names a path consists of.
    ///
    private func names(of path: String) -> Names {
        path.utf8.split(separator: UInt8(ascii: "/")).map(Array.init)
    }

    ///
    /// The path which consists of the given names.
    ///
    private func path(of names: Names, isDirectory: Bool) -> String {
        "/" + names.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "/") + (isDirectory && names.isEmpty == false ? "/" : "")
    }

    ///
    /// The entity tag of an item without quotes, which is another one for another content or modification date.
    ///
    private func entityTag(of item: (content: Data?, modification: Date)) -> String {
        "\(item.content.hashValue)-\(item.modification.hashValue)"
    }

    ///
    /// A date in the format of the `getlastmodified` property, which has no fraction of a second.
    ///
    private func httpDate(of date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "E, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.string(from: date)
    }
}
