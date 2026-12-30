// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// This is the JSON response as returned by the server for `GET /ocs/v2.php/search/providers/<id>/search`.
///
/// This is a data transfer object covering the OCS envelope and what ``Server/search(_:in:limit:)`` maps onto the public ``SearchResult``.
///
struct SearchResponse: Decodable {
    ///
    /// The OCS envelope.
    ///
    struct OCS: Decodable {
        ///
        /// What a provider found.
        ///
        struct Page: Decodable {
            ///
            /// A single result.
            ///
            struct Entry: Decodable {
                ///
                /// The address of the picture, which becomes ``SearchResult/thumbnail``, or an empty string.
                ///
                let thumbnailUrl: String

                ///
                /// The title, which becomes ``SearchResult/title``.
                ///
                let title: String

                ///
                /// The second line, which becomes ``SearchResult/subtitle``.
                ///
                let subline: String

                ///
                /// The path or the address the result opens at, which becomes ``SearchResult/address``, or an empty string.
                ///
                let resourceUrl: String

                ///
                /// Further details, which become ``SearchResult/attributes``.
                ///
                let attributes: [String: String]

                ///
                /// The keys a result is decoded from, which are the names the server sends.
                ///
                private enum CodingKeys: String, CodingKey {
                    case thumbnailUrl
                    case title
                    case subline
                    case resourceUrl
                    case attributes
                }

                ///
                /// Decode a result, whose attributes the server sends as an empty array when there are none.
                ///
                init(from decoder: any Decoder) throws {
                    let container = try decoder.container(keyedBy: CodingKeys.self)
                    thumbnailUrl = try container.decode(String.self, forKey: .thumbnailUrl)
                    title = try container.decode(String.self, forKey: .title)
                    subline = try container.decode(String.self, forKey: .subline)
                    resourceUrl = try container.decode(String.self, forKey: .resourceUrl)
                    attributes = (try? container.decode([String: String].self, forKey: .attributes)) ?? [:]
                }
            }

            ///
            /// The results in the order of the provider.
            ///
            let entries: [Entry]
        }

        ///
        /// What the provider found.
        ///
        let data: Page
    }

    ///
    /// The OCS envelope.
    ///
    let ocs: OCS
}
