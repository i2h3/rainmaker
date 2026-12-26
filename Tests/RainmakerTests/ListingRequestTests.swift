// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// About how the listing of a folder reads what a recorded fixture does not contain: locked items and a folder whose size the server does not know.
///
/// The properties of the locks are the ones the lock app of Nextcloud 31 to 35 sends for each kind of lock, with those it answers with `404` left out.
///
@Suite("Listing Requests") struct ListingRequestTests {
    ///
    /// The server the listings are requested from.
    ///
    private func makeServer(session: any Requesting) -> Server {
        Server(address: URL(string: "http://localhost/")!, password: "admin", user: "admin", session: session, userAgent: "RainmakerTests")
    }

    ///
    /// The answer to a listing of the root folder, which holds an ordinary file and one more item with the given name, size and further properties.
    ///
    private func listing(name: String, size: String = "12", properties: String = "") -> MockRequesting {
        func response(_ path: String, size: String, isDirectory: Bool, properties: String = "") -> String {
            """
            <d:response><d:href>/remote.php/dav/files/admin/\(path)</d:href><d:propstat><d:prop>
            <d:getlastmodified>Tue, 14 Nov 2023 22:13:20 GMT</d:getlastmodified><d:getetag>&quot;\(path.hashValue)&quot;</d:getetag><d:displayname>\(path.isEmpty ? "admin" : path)</d:displayname>
            <d:resourcetype>\(isDirectory ? "<d:collection/>" : "")</d:resourcetype>\(isDirectory ? "" : "<d:getcontenttype>text/markdown</d:getcontenttype>")
            <nc:creation_time>0</nc:creation_time><nc:upload_time>1700000000</nc:upload_time><oc:size>\(size)</oc:size><oc:id>id-\(path)</oc:id><oc:fileid>1</oc:fileid>
            <oc:permissions>RGDNVW</oc:permissions><oc:owner-id>admin</oc:owner-id><oc:owner-display-name>admin</oc:owner-display-name>\(properties)
            </d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>
            """
        }

        let items = response("", size: "24", isDirectory: true) + response("Readme.md", size: "12", isDirectory: false) + response(name, size: size, isDirectory: name.hasSuffix("/"), properties: properties)

        return MockRequesting(string: #"<?xml version="1.0"?><d:multistatus xmlns:d="DAV:" xmlns:oc="http://owncloud.org/ns" xmlns:nc="http://nextcloud.org/ns">"# + items + "</d:multistatus>", statusCode: 207)
    }

    ///
    /// The one item of `listing` besides the ordinary file, after checking that the latter is listed as well.
    ///
    private func item(in listing: MockRequesting) async throws -> Item {
        let items: [Item] = try await makeServer(session: listing).enumerate(at: "/", recursively: false)
        #expect(items.count == 2)
        #expect(items.first?.name == "Readme.md")
        #expect(items.first?.size == 12)
        #expect(items.first?.lock == nil)
        return try #require(items.last)
    }

    @Test("A folder the server has not scanned yet has no size")
    func unknownSize() async throws {
        #expect(try await item(in: listing(name: "External/", size: "-1")).size == nil)
    }

    @Test("A lock of a user names the user and its end")
    func userLock() async throws {
        let properties = "<nc:lock>1</nc:lock><nc:lock-owner>alice</nc:lock-owner><nc:lock-owner-displayname>Alice</nc:lock-owner-displayname><nc:lock-owner-type>0</nc:lock-owner-type><nc:lock-time>1700000000</nc:lock-time><nc:lock-timeout>1800</nc:lock-timeout>"
        #expect(try await item(in: listing(name: "Locked.md", properties: properties)).lock == .user(owner: User(id: "alice", displayName: "Alice"), time: Date(timeIntervalSince1970: 1_700_000_000), timeOut: Date(timeIntervalSince1970: 1_700_001_800)))
    }

    @Test("A lock of an app names the app and nobody")
    func appLock() async throws {
        let properties = "<nc:lock>1</nc:lock><nc:lock-owner-displayname>Text</nc:lock-owner-displayname><nc:lock-owner-type>1</nc:lock-owner-type><nc:lock-owner-editor>text</nc:lock-owner-editor><nc:lock-time>1700000000</nc:lock-time><nc:lock-timeout>1800</nc:lock-timeout>"
        #expect(try await item(in: listing(name: "Locked.md", properties: properties)).lock == .app(editor: "text", name: "Text", time: Date(timeIntervalSince1970: 1_700_000_000), timeOut: Date(timeIntervalSince1970: 1_700_001_800)))
    }

    @Test("A lock of a client names the user")
    func tokenLock() async throws {
        let properties = "<nc:lock>1</nc:lock><nc:lock-owner>alice</nc:lock-owner><nc:lock-owner-displayname>Alice (Desktop client)</nc:lock-owner-displayname><nc:lock-owner-type>2</nc:lock-owner-type><nc:lock-time>1700000000</nc:lock-time><nc:lock-timeout>1800</nc:lock-timeout>"
        #expect(try await item(in: listing(name: "Locked.md", properties: properties)).lock == .token(owner: User(id: "alice", displayName: "Alice (Desktop client)"), time: Date(timeIntervalSince1970: 1_700_000_000), timeOut: Date(timeIntervalSince1970: 1_700_001_800)))
    }

    @Test("A lock without a lifetime has no end", arguments: ["0", "-1"])
    func endlessLock(lifetime: String) async throws {
        let properties = "<nc:lock>1</nc:lock><nc:lock-owner>alice</nc:lock-owner><nc:lock-owner-type>0</nc:lock-owner-type><nc:lock-time>1700000000</nc:lock-time><nc:lock-timeout>\(lifetime)</nc:lock-timeout>"
        #expect(try await item(in: listing(name: "Locked.md", properties: properties)).lock == .user(owner: User(id: "alice", displayName: "alice"), time: Date(timeIntervalSince1970: 1_700_000_000), timeOut: nil))
    }

    @Test("An item which was unlocked has no lock")
    func unlocked() async throws {
        #expect(try await item(in: listing(name: "Unlocked.md", properties: "<nc:lock></nc:lock>")).lock == nil)
    }
}
