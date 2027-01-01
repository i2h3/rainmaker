// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
import Rainmaker
import Testing

///
/// About how the listing of a folder reads what a recorded fixture does not contain: locked and encrypted items, comments, unusual names and permissions, values with white space around them, a folder whose size and date the server does not know, an item without an owner or a name, one without what identifies it, and a server or an account with another path than the recorded one.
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
    /// The answer to a listing of the root folder, which holds an ordinary file and one more item with the given name and properties, without those named in `missing`.
    ///
    private func listing(name: String, size: String = "12", modification: String? = "Tue, 14 Nov 2023 22:13:20 GMT", permissions: String = "RGDNVW", properties: String = "", missing: [String] = []) -> MockRequesting {
        let root = "/remote.php/dav/files/admin/"
        let item = multistatusItem(multistatusItem(root + name, size: size, modification: modification, permissions: permissions, properties: properties), lacking: missing)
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

    ///
    /// The same answer with white space around every value except for the names and the former paths of files.
    ///
    private func padded(_ answer: String) -> String {
        answer.replacingOccurrences(of: "<((?!d:displayname|nc:trashbin-filename|nc:trashbin-original-location)[^<>/]+)>([^<>\n]+)</", with: "<$1>\n  $2\n</", options: .regularExpression)
    }

    @Test("A folder the server has not scanned yet has no size and no known date")
    func unscannedFolder() async throws {
        let folder = try await item(in: listing(name: "External/", size: "-1", modification: nil))
        #expect(folder.size == nil)
        #expect(folder.modification == Date(timeIntervalSince1970: 0))
    }

    @Test("The information about a folder the server has not scanned yet has no size")
    func unscannedFolderInformation() async throws {
        let session = MockRequesting(string: multistatus([multistatusItem("/remote.php/dav/files/admin/External/", size: "-1")]), statusCode: 207)
        #expect(try await makeServer(session: session).info("/External").size == nil)
    }

    @Test("A name keeps its white space", arguments: [" Notes.md ", "\u{A0}"])
    func whiteSpace(name: String) async throws {
        #expect(try await item(in: listing(name: name)).name == name)
    }

    @Test("The name and the former path of a deleted item keep their white space", arguments: [" Notes.md ", "\u{A0}"])
    func deletedWhiteSpace(name: String) async throws {
        let properties = "<nc:trashbin-filename>\(name)</nc:trashbin-filename><nc:trashbin-original-location>\(name)</nc:trashbin-original-location><nc:trashbin-deletion-time>1700000000</nc:trashbin-deletion-time>"
        let session = MockRequesting(string: multistatus([multistatusItem("/remote.php/dav/trashbin/admin/trash/\(name).d1700000000", properties: properties)]), statusCode: 207)
        let item = try #require(try await makeServer(session: session).trash().first)
        #expect(item.name == name)
        #expect(item.originalLocation == name)
    }

    @Test("White space around any other value does not matter")
    func paddedValues() async throws {
        let root = "/remote.php/dav/files/admin/"
        let properties = "<oc:favorite>1</oc:favorite><nc:is-mount-root>true</nc:is-mount-root><nc:has-preview>true</nc:has-preview><nc:hidden>true</nc:hidden><oc:comments-href>/remote.php/dav/comments/files/1</oc:comments-href><oc:comments-count>3</oc:comments-count><oc:comments-unread>2</oc:comments-unread><nc:lock>1</nc:lock><nc:lock-owner-displayname>Alice</nc:lock-owner-displayname><nc:lock-time>1700000000</nc:lock-time><nc:lock-timeout>1800</nc:lock-timeout>"
        let file = multistatusItem(root + "Notes.md", properties: properties + "<nc:lock-owner>alice</nc:lock-owner><nc:lock-owner-type>0</nc:lock-owner-type>")
        let folder = multistatusItem(root + "Secret/", properties: properties + "<nc:lock-owner-editor>text</nc:lock-owner-editor><nc:lock-owner-type>1</nc:lock-owner-type><nc:is-encrypted>1</nc:is-encrypted><d:quota-used-bytes>1</d:quota-used-bytes><d:quota-available-bytes>2</d:quota-available-bytes>")
        let listing = multistatus([multistatusItem(root), file, folder])

        let expected: [Item] = try await makeServer(session: MockRequesting(string: listing, statusCode: 207)).enumerate(at: "/", recursively: false)
        let items: [Item] = try await makeServer(session: MockRequesting(string: padded(listing), statusCode: 207)).enumerate(at: "/", recursively: false)
        #expect(items.count == 2)
        #expect(items == expected)
    }

    @Test("White space around any other value of a deleted item does not matter")
    func paddedDeletedValues() async throws {
        let path = "/remote.php/dav/trashbin/admin/trash/Notes.md.d1700000000"
        let properties = "<nc:trashbin-filename>Notes.md</nc:trashbin-filename><nc:trashbin-original-location>Notes.md</nc:trashbin-original-location><nc:trashbin-deletion-time>1700000000</nc:trashbin-deletion-time>"
        let item = multistatusItem(path, properties: properties)
        let itemWithoutSize = multistatusItem(multistatusItem(path, properties: properties + "<d:getcontentlength>12</d:getcontentlength>"), lacking: ["oc:size"])
        let listing = multistatus([item, itemWithoutSize])

        let expected = try await makeServer(session: MockRequesting(string: listing, statusCode: 207)).trash()
        #expect(expected.map(\.size) == [12, 12])
        #expect(try await makeServer(session: MockRequesting(string: padded(listing), statusCode: 207)).trash() == expected)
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

    @Test("A listing fails as a whole when an item lacks what identifies it, its version or what it allows", arguments: ["oc:fileid", "oc:id", "d:getetag", "nc:creation_time", "oc:size", "oc:permissions"])
    func missingProperty(name: String) async {
        await #expect {
            let _: [Item] = try await makeServer(session: listing(name: "Notes.md", missing: [name])).enumerate(at: "/", recursively: false)
        } throws: { error in
            guard case RainmakerError.responseDecodingFailed = error else {
                return false
            }

            return true
        }
    }

    @Test("An item has the permissions this library knows, which can be none", arguments: [("RGDNVCKX", [.share, .read, .delete, .rename, .move, .createFile, .createDirectory]), ("", []), (" ", [])] as [(String, Set<Permission>)])
    func permissions(letters: String, expected: Set<Permission>) async throws {
        #expect(try await item(in: listing(name: "Notes.md", permissions: letters)).permissions == expected)
    }

    @Test("An item the server names no owner for has none")
    func missingOwner() async throws {
        let notes = try await item(in: listing(name: "Notes.md", missing: ["oc:owner-id", "oc:owner-display-name"]))
        #expect(notes.owner == nil)

        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(notes)) as? [String: Any])
        #expect(object.keys.contains("owner") == false)
    }

    @Test("An item whose owner has a blank identifier has none")
    func blankOwner() async throws {
        let listing = multistatus([multistatusItem("/remote.php/dav/files/admin/Notes.md")]).replacingOccurrences(of: "<oc:owner-id>admin<", with: "<oc:owner-id> <")
        #expect(try await makeServer(session: MockRequesting(string: listing, statusCode: 207)).info("/Notes.md").owner == nil)
    }

    @Test("An owner without a display name goes by the identifier")
    func missingOwnerDisplayName() async throws {
        #expect(try await item(in: listing(name: "Notes.md", missing: ["oc:owner-display-name"])).owner == User(id: "admin", displayName: "admin"))
    }

    @Test("An item without a display name goes by the end of its path", arguments: ["Notes #1.md", "Folder #1/"])
    func missingDisplayName(path: String) async throws {
        let item = try await item(in: listing(name: path, missing: ["d:displayname"]))
        #expect(item.name == path.replacingOccurrences(of: "/", with: ""))
    }

    @Test("An encrypted folder is marked as such, but never a file", arguments: [("Secret/", "1", true), ("Secret/", "0", false), ("Secret.md", "1", false)])
    func encryption(name: String, value: String, isEncrypted: Bool) async throws {
        #expect(try await item(in: listing(name: name, properties: "<nc:is-encrypted>\(value)</nc:is-encrypted>")).isEncrypted == isEncrypted)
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

    @Test("An item of another account is refused, also when its identifier begins with that of the account")
    func otherAccount() async {
        let session = MockRequesting(string: multistatus([multistatusItem("/remote.php/dav/files/admin2/Readme.md")]), statusCode: 207)

        await #expect {
            let _: [Item] = try await makeServer(session: session).enumerate(at: "/", recursively: false)
        } throws: { error in
            guard case RainmakerError.responseDecodingFailed = error else {
                return false
            }

            return true
        }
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

    @Test("An item stays locked when the server does not tell which app locked it")
    func anonymousAppLock() async throws {
        let properties = "<nc:lock>1</nc:lock><nc:lock-owner-type>1</nc:lock-owner-type><nc:lock-time>1700000000</nc:lock-time><nc:lock-timeout>1800</nc:lock-timeout>"
        #expect(try await item(in: listing(name: "Locked.md", properties: properties)).lock == .app(editor: nil, name: nil, time: Date(timeIntervalSince1970: 1_700_000_000), timeOut: Date(timeIntervalSince1970: 1_700_001_800)))
    }

    @Test("A lock of a client names the user")
    func tokenLock() async throws {
        let properties = "<nc:lock>1</nc:lock><nc:lock-owner>alice</nc:lock-owner><nc:lock-owner-displayname>Alice (Desktop client)</nc:lock-owner-displayname><nc:lock-owner-type>2</nc:lock-owner-type><nc:lock-time>1700000000</nc:lock-time><nc:lock-timeout>1800</nc:lock-timeout>"
        #expect(try await item(in: listing(name: "Locked.md", properties: properties)).lock == .token(owner: User(id: "alice", displayName: "Alice (Desktop client)"), time: Date(timeIntervalSince1970: 1_700_000_000), timeOut: Date(timeIntervalSince1970: 1_700_001_800)))
    }

    @Test("An item stays locked when another server does not tell the identifier of the owner", arguments: [("0", Lock.user), ("2", Lock.token)])
    func remoteLock(type: String, lock: @Sendable (User, Date, Date?) -> Lock) async throws {
        let properties = "<nc:lock>1</nc:lock><nc:lock-owner></nc:lock-owner><nc:lock-owner-displayname>Alice@cloud.example.com</nc:lock-owner-displayname><nc:lock-owner-type>\(type)</nc:lock-owner-type><nc:lock-time>1700000000</nc:lock-time><nc:lock-timeout>1800</nc:lock-timeout>"
        #expect(try await item(in: listing(name: "Locked.md", properties: properties)).lock == lock(User(id: "", displayName: "Alice@cloud.example.com"), Date(timeIntervalSince1970: 1_700_000_000), Date(timeIntervalSince1970: 1_700_001_800)))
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
