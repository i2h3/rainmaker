// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// Write the answer to a WebDAV listing which holds the given items, each of them written by ``multistatusItem(_:displayName:size:modification:entityTag:permissions:properties:)``.
///
/// The recorded fixtures hold only what the test server held, so the tests about everything else write the answer of the server themselves.
///
/// - Parameters:
///     - items: The XML of the items in the order they are listed.
///
func multistatus(_ items: [String]) -> String {
    #"<?xml version="1.0"?><d:multistatus xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns" xmlns:nc="http://nextcloud.org/ns">"# + items.joined() + "</d:multistatus>"
}

///
/// Write one item of a ``multistatus(_:)`` with the properties the server sends for every item.
///
/// - Parameters:
///     - path: The path on the host, which ends with a slash for a folder and which is percent-encoded here as the server does it.
///     - displayName: The name the server displays, or `nil` for the one in the path.
///     - size: The size in bytes, which is negative for a folder whose size the server does not know.
///     - modification: The date of the last modification, or `nil` to leave the property out.
///     - entityTag: The entity tag without quotes, or `nil` for one which depends on the path alone.
///     - permissions: The letters of the permissions.
///     - properties: The XML of further properties.
///
func multistatusItem(_ path: String, displayName: String? = nil, size: String = "12", modification: String? = "Tue, 14 Nov 2023 22:13:20 GMT", entityTag: String? = nil, permissions: String = "RGDNVW", properties: String = "") -> String {
    let href = path.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_.~()/:@"))) ?? path
    // Cut between Unicode scalars, because a name may start with a mark which would merge with the slash.
    let name = path.unicodeScalars.split(separator: "/").last.map { String($0) } ?? ""
    let isDirectory = path.hasSuffix("/")

    return """
    <d:response><d:href>\(href)</d:href><d:propstat><d:prop>
    \(modification.map { "<d:getlastmodified>\($0)</d:getlastmodified>" } ?? "")<d:getetag>&quot;\(entityTag ?? String(path.hashValue))&quot;</d:getetag><d:displayname>\(displayName ?? name)</d:displayname>
    <d:resourcetype>\(isDirectory ? "<d:collection/>" : "")</d:resourcetype>\(isDirectory ? "" : "<d:getcontenttype>text/markdown</d:getcontenttype>")
    <nc:creation_time>0</nc:creation_time><nc:upload_time>1700000000</nc:upload_time><oc:size>\(size)</oc:size><oc:id>id-\(name)</oc:id><oc:fileid>1</oc:fileid>
    <oc:permissions>\(permissions)</oc:permissions><oc:owner-id>admin</oc:owner-id><oc:owner-display-name>admin</oc:owner-display-name>\(properties)
    </d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>
    """
}

///
/// Take properties away from an item written by ``multistatusItem(_:displayName:size:modification:entityTag:permissions:properties:)`` and list them with the status `404` instead, as the server does with those it has no value for.
///
/// - Parameters:
///     - item: The XML of the item.
///     - properties: The names of the properties with their prefix, such as `oc:owner-id`.
///
func multistatusItem(_ item: String, lacking properties: [String]) -> String {
    let rest = properties.reduce(item) { $0.replacingOccurrences(of: "<\($1)>[^<]*</\($1)>", with: "", options: .regularExpression) }
    let names = properties.map { "<\($0)/>" }.joined()
    return rest.replacingOccurrences(of: "</d:response>", with: "<d:propstat><d:prop>\(names)</d:prop><d:status>HTTP/1.1 404 Not Found</d:status></d:propstat></d:response>")
}
