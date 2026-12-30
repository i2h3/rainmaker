// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A part of the server which its unified search covers, such as files, Talk messages, notes or calendar events, as ``Server/searchProviders()`` lists it.
///
/// ``Server/search(_:in:limit:)`` searches it by its ``id``.
///
public struct SearchProvider: Model, Hashable, Identifiable {
    ///
    /// The unique identifier of the provider, e.g. `"files"` or `"talk-message"`.
    ///
    public let id: String

    ///
    /// The identifier of the app the provider belongs to, e.g. `"spreed"` for Talk, whose messages and conversations have a provider each.
    ///
    public let app: String

    ///
    /// The name to present the provider under, translated into the account's language, e.g. `"Files"`.
    ///
    public let name: String

    ///
    /// The address of the provider's icon, which usually is an SVG image, or `nil` when it has none.
    ///
    public let icon: URL?

    ///
    /// Whether the provider passes the term on to a service outside of the server, so that it should only be searched when the user wants that.
    ///
    /// Before Nextcloud 32, the server does not tell and this is always `false`.
    ///
    public let isExternal: Bool

    ///
    /// Create a provider from its parts, for example to fake one in a test or a preview.
    ///
    /// - Parameters:
    ///     - id: The unique identifier of the provider.
    ///     - app: The identifier of the app the provider belongs to.
    ///     - name: The name to present the provider under.
    ///     - icon: The address of the provider's icon.
    ///     - isExternal: Whether the provider passes the term on to a service outside of the server.
    ///
    public init(id: String, app: String, name: String, icon: URL? = nil, isExternal: Bool = false) {
        self.id = id
        self.app = app
        self.name = name
        self.icon = icon
        self.isExternal = isExternal
    }
}
