// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// This is the JSON response as returned by the server for `GET /ocs/v2.php/search/providers`.
///
/// This is a data transfer object covering the OCS envelope and what ``Server/searchProviders()`` maps onto the public ``SearchProvider``.
/// The server sends more about a provider, such as the filters it understands, which is deliberately not decoded, so that a change to any of it cannot break the listing.
///
struct SearchProvidersResponse: Decodable {
    ///
    /// The OCS envelope.
    ///
    struct OCS: Decodable {
        ///
        /// A single provider.
        ///
        struct Provider: Decodable {
            ///
            /// The identifier, which becomes ``SearchProvider/id``.
            ///
            let id: String

            ///
            /// The app the provider belongs to, which becomes ``SearchProvider/app``.
            ///
            let appId: String

            ///
            /// The translated name, which becomes ``SearchProvider/name``.
            ///
            let name: String

            ///
            /// The path or the address of the icon, which becomes ``SearchProvider/icon``, or an empty string.
            ///
            let icon: String

            ///
            /// Whether the provider asks a service outside of the server, which becomes ``SearchProvider/isExternal`` and which only Nextcloud 32 and newer send.
            ///
            let isExternalProvider: Bool?
        }

        ///
        /// The providers in the order the server presents them in.
        ///
        let data: [Provider]
    }

    ///
    /// The OCS envelope.
    ///
    let ocs: OCS
}
