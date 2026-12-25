// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// The status of a Nextcloud server as ``Server/status()`` reports it from `status.php`.
///
/// This needs no credentials, so a client can check whether an address points to a usable Nextcloud server before it begins a login flow with ``Server/login()``.
/// It also tells whether the server is in maintenance, in which case a failed request says nothing about the credentials of an account, and whether the server needs a database upgrade, which its administrator must run before clients can use it.
///
public struct ServerStatus: Model, Equatable {
    ///
    /// Whether the server is installed; a server which is not installed yet needs the installation wizard before it can serve clients.
    ///
    public let isInstalled: Bool

    ///
    /// Whether the server is in maintenance mode, in which case it answers requests with a maintenance page rather than with the requested resource.
    ///
    public let isInMaintenance: Bool

    ///
    /// Whether the server needs a database upgrade, which its administrator must run before clients can use it.
    ///
    public let needsDatabaseUpgrade: Bool

    ///
    /// The version of the server, e.g. `"33.0.3"`.
    ///
    public let version: String

    ///
    /// The product name of the server, which is `"Nextcloud"` unless the installation is branded.
    ///
    public let productName: String

    ///
    /// Create a server status from its parts, for example to fake one in a test or a preview.
    ///
    /// - Parameters:
    ///     - isInstalled: Whether the server is installed.
    ///     - isInMaintenance: Whether the server is in maintenance mode.
    ///     - needsDatabaseUpgrade: Whether the server needs a database upgrade.
    ///     - version: The version of the server.
    ///     - productName: The product name of the server.
    ///
    public init(isInstalled: Bool, isInMaintenance: Bool, needsDatabaseUpgrade: Bool, version: String, productName: String) {
        self.isInstalled = isInstalled
        self.isInMaintenance = isInMaintenance
        self.needsDatabaseUpgrade = needsDatabaseUpgrade
        self.version = version
        self.productName = productName
    }
}
