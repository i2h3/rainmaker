// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// This is the JSON response as returned by the server for `GET /status.php`.
///
/// This is a data transfer object covering the fields ``Server/status()`` maps onto the public ``ServerStatus``.
/// The server sends more fields, such as `version`, which has a fourth number, `edition` and `extendedSupport`, which are deliberately not decoded, so that a change to any of them cannot break the lookup.
///
struct StatusResponse: Decodable {
    ///
    /// Whether the server is installed, which becomes ``ServerStatus/isInstalled``.
    ///
    let installed: Bool

    ///
    /// Whether the server is in maintenance mode, which becomes ``ServerStatus/isInMaintenance``.
    ///
    let maintenance: Bool

    ///
    /// Whether the server needs a database upgrade, which becomes ``ServerStatus/needsDatabaseUpgrade``.
    ///
    let needsDbUpgrade: Bool

    ///
    /// The version of the server, which becomes ``ServerStatus/version``.
    ///
    let versionstring: String

    ///
    /// The product name of the server, which becomes ``ServerStatus/productName``.
    ///
    let productname: String
}
