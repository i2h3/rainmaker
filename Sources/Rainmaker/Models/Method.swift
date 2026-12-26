// SPDX-FileCopyrightText: 2025 Iva Horn
// SPDX-License-Identifier: MIT

///
/// HTTP request methods.
///
/// The enum is marked as nonexhaustive, so a later minor version can add cases, and a switch in another package needs `@unknown default`.
///
@nonexhaustive
public enum Method: String, Sendable {
    ///
    /// Fetching a resource.
    ///
    case get = "GET"

    ///
    /// Sending data to a resource.
    ///
    case post = "POST"

    ///
    /// Upload or replace a resource with the request body.
    ///
    case put = "PUT"

    ///
    /// Fetch properties of remote items.
    ///
    case propfind = "PROPFIND"

    ///
    /// Create a new collection (directory) on a WebDAV server.
    ///
    case mkcol = "MKCOL"

    ///
    /// Delete a remote item.
    ///
    case delete = "DELETE"

    ///
    /// Relocate (move and/or rename) a remote item.
    ///
    case move = "MOVE"
}
