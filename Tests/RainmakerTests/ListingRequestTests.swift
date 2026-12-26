// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
import Rainmaker
import Testing

///
/// About how the listing of a folder reads what a recorded fixture does not contain: locked and encrypted items, comments, unusual names and permissions, a folder whose size and date the server does not know, and a server or an account with another path than the recorded one.
///
/// The properties of the locks are the ones the lock app of Nextcloud 31 to 35 sends for each kind of lock, with those it answers with `404` left out.
///
/// The library is imported without `@testable`, so that everything an item tells has to be public.
///
@Suite("Listing Requests") struct ListingRequestTests {
    ///
    /// The paths a server is installed below, and the identifiers of accounts, which the server puts into the path of every item: a subfolder, and characters it percent-encodes.
    ///
    static let roots = [("/cloud", "admin"), ("", "Jane Doe"), ("/cloud", "o'brien")]

    ///
    /// The server the listings are requested from.
    ///
    private func makeServer(session: any Requesting, subfolder: String = "", user: String = "admin") -> Server {
        Server(address: URL(string: "http://localhost\(subfolder)/")!, password: "admin", user: user, session: session, userAgent: "RainmakerTests")
    }

    ///
    /// The answer to a listing of the root folder, which holds an ordinary file and one more item with the given name and properties.
    ///
    private func listing(name: String, size: String = "12", modification: String? = "Tue, 14 Nov 2023 22:13:20 GMT", permissions: String = "RGDNVW", properties: String = "") -> MockRequesting {
        let root = "/remote.php/dav/files/admin/"
        let item = multistatusItem(root + name, size: size, modification: modification, permissions: permissions, properties: properties)
        return MockRequesting(string: multistatus([multistatusItem(root, size: "24"), multistatusItem(root + "Readme.md"), item]), statusCode: 207)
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

    @Test("A folder the server has not scanned yet has no size and no known date")
    func unscannedFolder() async throws {
        let folder = try await item(in: listing(name: "External/", size: "-1", modification: nil))
        #expect(folder.size == nil)
        #expect(folder.modification == Date(timeIntervalSince1970: 0))
    }

    @Test("A name keeps its white space", arguments: [" Notes.md ", "\u{A0}"])
    func whiteSpace(name: String) async throws {
        #expect(try await item(in: listing(name: name)).name == name)
    }

    @Test("An item tells the number of its file, also when it is encoded")
    func fileId() async throws {
        let notes = try await item(in: listing(name: "Notes.md"))
        #expect(notes.fileId == 1)
        #expect(notes.id == "id-Notes.md")

        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(notes)) as? [String: Any])
        #expect(object["fileId"] as? Int == 1)
    }

    @Test("An item without a number of its file is refused", arguments: ["", "one"])
    func invalidFileId(value: String) async {
        let answer = multistatus([multistatusItem("/remote.php/dav/files/admin/Notes.md")]).replacingOccurrences(of: "<oc:fileid>1<", with: "<oc:fileid>\(value)<")

        await #expect {
            let _: [Item] = try await makeServer(session: MockRequesting(string: answer, statusCode: 207)).enumerate(at: "/", recursively: false)
        } throws: { error in
            guard case RainmakerError.responseDecodingFailed = error else {
                return false
            }

            return true
        }
    }

    @Test("A permission this library does not know is left out")
    func unknownPermission() async throws {
        #expect(try await item(in: listing(name: "Notes.md", permissions: "RG?")).permissions == [.share, .read])
    }

    @Test("An encrypted folder is marked as such", arguments: [("1", true), ("0", false)])
    func encryption(value: String, isEncrypted: Bool) async throws {
        #expect(try await item(in: listing(name: "Secret/", properties: "<nc:is-encrypted>\(value)</nc:is-encrypted>")).isEncrypted == isEncrypted)
    }

    @Test("An item tells about its comments")
    func comments() async throws {
        let comments = try await item(in: listing(name: "Notes.md", properties: "<oc:comments-href>/remote.php/dav/comments/files/1</oc:comments-href><oc:comments-count>3</oc:comments-count><oc:comments-unread>2</oc:comments-unread>")).comments
        #expect(comments.path == "/remote.php/dav/comments/files/1")
        #expect(comments.count == 3)
        #expect(comments.unread == 2)
    }

    @Test("The path of an item is relative to the files of the account", arguments: roots)
    func itemPath(subfolder: String, user: String) async throws {
        let root = "\(subfolder)/remote.php/dav/files/\(user)/"
        let session = MockRequesting(string: multistatus([multistatusItem(root), multistatusItem(root + "Readme.md")]), statusCode: 207)
        let items: [Item] = try await makeServer(session: session, subfolder: subfolder, user: user).enumerate(at: "/", recursively: false)
        #expect(items.map(\.path) == ["/Readme.md"])
    }

    @Test("The path of a deleted item is relative to the trash bin of the account", arguments: roots)
    func trashItemPath(subfolder: String, user: String) async throws {
        let root = "\(subfolder)/remote.php/dav/trashbin/\(user)/trash/"
        let properties = "<nc:trashbin-filename>Readme.md</nc:trashbin-filename><nc:trashbin-original-location>Readme.md</nc:trashbin-original-location><nc:trashbin-deletion-time>1700000000</nc:trashbin-deletion-time>"
        let session = MockRequesting(string: multistatus([multistatusItem(root), multistatusItem(root + "Readme.md.d1700000000", properties: properties)]), statusCode: 207)
        let items = try await makeServer(session: session, subfolder: subfolder, user: user).trash()
        #expect(items.map(\.path) == ["/Readme.md.d1700000000"])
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
