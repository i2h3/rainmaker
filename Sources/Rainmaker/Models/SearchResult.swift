// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// Something the unified search of the server found, such as a file, a message or an event, as ``Server/search(_:in:limit:)`` returns it.
///
/// Its texts can be empty, and what somebody wrote comes as it is, with line breaks and Markdown.
///
public struct SearchResult: Model, Hashable {
    ///
    /// The title, such as the name of a file.
    ///
    public let title: String

    ///
    /// What to present below the title, such as the folder of a file or the text of a message.
    ///
    public let subtitle: String

    ///
    /// The address the result opens at in a browser, or `nil` when the provider does not name a valid one.
    ///
    /// Open it only when the user chose the result, because opening it can have an effect: the server also finds the entry which logs the user out.
    ///
    public let address: URL?

    ///
    /// The address of a small picture, such as the preview of a file or the avatar of a person, or `nil` when there is none.
    ///
    /// The server only sends some of them, such as the preview of a file, to a request with the credentials of the account, which belong to no other host than that of ``Server/address``.
    ///
    public let thumbnail: URL?

    ///
    /// Further details with which a client can open the result by itself, which differ between the providers and can be empty.
    ///
    /// For example, a file comes with its `fileId` and `path`, and a Talk message with its `conversation` and `messageId`.
    ///
    public let attributes: [String: String]

    ///
    /// Create a result from its parts, for example to fake one in a test or a preview.
    ///
    /// - Parameters:
    ///     - title: The title.
    ///     - subtitle: What to present below the title.
    ///     - address: The address the result opens at in a browser.
    ///     - thumbnail: The address of a small picture.
    ///     - attributes: Further details with which a client can open the result by itself.
    ///
    public init(title: String, subtitle: String = "", address: URL? = nil, thumbnail: URL? = nil, attributes: [String: String] = [:]) {
        self.title = title
        self.subtitle = subtitle
        self.address = address
        self.thumbnail = thumbnail
        self.attributes = attributes
    }
}
