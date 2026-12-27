// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A single entry in the apps navigation a Nextcloud server advertises for the authenticated user.
///
/// These are the server apps (e.g. Files, Photos, Activity) which a client can surface in its own navigation, and ``href`` is the address each of them opens.
///
public struct NavigationItem: Model, Hashable, Identifiable, Decodable {
    ///
    /// The unique identifier of the entry, e.g. `"files"`, which is that of its app for most entries, see ``app``.
    ///
    public let id: String

    ///
    /// The sort order determining the position of the app in the navigation.
    ///
    public let order: Int

    ///
    /// The address of the app, which is a path from the root of the host, e.g. `"/apps/files/"`, or a complete address, e.g. `"https://cloud.example.com/apps/spreed/"` for Talk.
    ///
    /// The path already contains the subfolder a server is installed in, so resolve it with `URL(string:relativeTo:)` against ``Server/address`` rather than appending it.
    ///
    public let href: String

    ///
    /// The path of the app icon from the root of the host, e.g. `"/apps/files/img/app.svg"`, to be resolved like ``href``.
    ///
    public let icon: String

    ///
    /// The type of the navigation entry, e.g. `"link"`.
    ///
    public let type: String

    ///
    /// The human readable display name of the app, e.g. `"Files"`.
    ///
    public let name: String

    ///
    /// The identifier of the app providing this entry, e.g. `"files"`, or `nil` when the server does not name it.
    ///
    /// The server leaves it out for an entry whose app did not state it and whose ``id`` is not the identifier of an enabled app, such as a link an administrator added.
    ///
    public let app: String?

    ///
    /// Whether this entry is currently active.
    ///
    public let isActive: Bool

    ///
    /// The number of unread items associated with the app.
    ///
    public let unread: UInt

    ///
    /// The CSS classes the server associates with this entry. Empty when there are none.
    ///
    public let classes: String

    ///
    /// Whether this app is the default app for the user.
    ///
    public let isDefault: Bool

    ///
    /// The keys a navigation item is decoded from, which are the names the server sends. Encoding uses the separate encoding keys below so that the server's naming does not leak into the encoded form.
    ///
    private enum CodingKeys: String, CodingKey {
        case id
        case order
        case href
        case icon
        case type
        case name
        case app
        case isActive = "active"
        case unread
        case classes
        case isDefault = "default"
    }

    // MARK: - Encodable

    ///
    /// The keys a navigation item is encoded under, which are the property names rather than the names the server sends.
    ///
    /// Encoding deliberately does not reuse ``CodingKeys``: those exist to read the server's payload and carry its naming, which would leak back out into anything this library encodes. Keeping the two apart is what makes the encoded form match the model a Swift caller sees, including where a property was renamed for clarity such as ``isActive`` over the server's `active`.
    ///
    private enum EncodingKeys: String, CodingKey {
        case id
        case order
        case href
        case icon
        case type
        case name
        case app
        case isActive
        case unread
        case classes
        case isDefault
    }

    ///
    /// Encode a navigation item under its property names, so that the encoded form mirrors this type rather than the server's payload.
    ///
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: EncodingKeys.self)

        try container.encode(id, forKey: .id)
        try container.encode(order, forKey: .order)
        try container.encode(href, forKey: .href)
        try container.encode(icon, forKey: .icon)
        try container.encode(type, forKey: .type)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(app, forKey: .app)
        try container.encode(isActive, forKey: .isActive)
        try container.encode(unread, forKey: .unread)
        try container.encode(classes, forKey: .classes)
        try container.encode(isDefault, forKey: .isDefault)
    }
}
