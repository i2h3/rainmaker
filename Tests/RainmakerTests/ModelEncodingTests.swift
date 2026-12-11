// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// About how the public data models encode themselves.
///
/// The models read the server's payload, whose field names are snake-cased and occasionally differ from what the model calls them. Those names must not leak back out when a model is encoded again, because the encoded form is part of what this library offers downstream and is what the command line interface prints. This suite guards that separation, which is easy to lose by reusing one set of coding keys for both directions.
///
/// No fixtures or network are involved: every model is decoded from a literal payload and encoded straight back.
///
@Suite("Model Encoding") struct ModelEncodingTests {
    ///
    /// Decode a model from a literal payload and return the keys of its encoded representation.
    ///
    private func encodedKeys<Value: Decodable & Encodable>(of _: Value.Type, from payload: String) throws -> Set<String> {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let value = try decoder.decode(Value.self, from: Data(payload.utf8))

        let data = try JSONEncoder().encode(value)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        return Set(object.keys)
    }

    @Test("Activity Item Encodes Under Its Property Names")
    func activityItem() throws {
        let payload = """
        {"activity_id":3,"app":"files","type":"file_changed","user":"admin","affecteduser":"admin","subject":"You changed Readme.md","subject_rich":["You changed {file}",{"file":{"type":"file","id":"72","name":"Readme.md","path":"Readme.md"}}],"message":"","message_rich":["",[]],"object_type":"files","object_id":72,"object_name":"/Readme.md","objects":{"72":"/Readme.md"},"link":"","icon":"","datetime":"2023-11-14T22:13:20+00:00"}
        """

        let keys = try encodedKeys(of: ActivityItem.self, from: payload)

        // The names the server sends must not survive a round trip.
        #expect(keys.isDisjoint(with: ["activity_id", "affecteduser", "datetime", "subject_rich", "message_rich", "object_type", "object_id", "object_name"]))

        #expect(keys == ["id", "app", "type", "user", "affectedUser", "creation", "subject", "subjectRich", "message", "messageRich", "objectType", "objectId", "objectName", "objects", "link", "icon", "previews"])
    }

    @Test("Notification Item Encodes Under Its Property Names")
    func notificationItem() throws {
        let payload = """
        {"notification_id":1,"app":"admin_notifications","user":"admin","datetime":"2023-11-14T22:13:20+00:00","object_type":"admin_notifications","object_id":"1","subject":"Hello, world!","message":"","link":"","icon":""}
        """

        let keys = try encodedKeys(of: NotificationItem.self, from: payload)

        #expect(keys.isDisjoint(with: ["notification_id", "datetime", "object_type", "object_id"]))
        #expect(keys == ["id", "app", "user", "creation", "objectType", "objectId", "subject", "message", "link", "icon"])
    }

    @Test("Note Encodes Under Its Property Names")
    func note() throws {
        let payload = """
        {"id":76,"etag":"be284e00488c61c101ee28309d235e0b","readonly":false,"modified":1376753464,"title":"New note","category":"sub-directory","content":"New note","favorite":false,"error":false,"errorType":"","internalPath":"/Notes/sub-directory/New note.md","shareTypes":[0,3],"isShared":true}
        """

        let keys = try encodedKeys(of: Note.self, from: payload)

        #expect(keys.isDisjoint(with: ["etag", "readonly", "favorite", "modified", "error", "internalPath"]))
        #expect(keys == ["id", "entityTag", "isReadOnly", "title", "category", "content", "hasError", "errorType", "isFavorite", "modification", "path", "isShared", "shareTypes"])
    }

    @Test("Note Without Path And Shares Decodes With Defaults")
    func noteWithoutPathAndShares() throws {
        let payload = """
        {"id":76,"etag":"be284e00488c61c101ee28309d235e0b","readonly":false,"modified":1376753464,"title":"New note","category":"","content":"New note","favorite":false,"error":false,"errorType":""}
        """

        let note = try JSONDecoder().decode(Note.self, from: Data(payload.utf8))

        // A payload written by hand may leave these out, which must not fail the decoding.
        #expect(note.path == nil)
        #expect(note.isShared == false)
        #expect(note.shareTypes.isEmpty)

        // The memberwise initializer defaults to exactly what such a payload decodes to, so a fake built with it compares equal to the decoded note.
        let made = Note(id: 76, entityTag: "be284e00488c61c101ee28309d235e0b", title: "New note", content: "New note", modification: Date(timeIntervalSince1970: 1_376_753_464))
        #expect(made == note)
    }

    @Test("Note Path And Shares Decode From The Server's Names")
    func notePathAndShares() throws {
        let payload = """
        {"id":76,"etag":"be284e00488c61c101ee28309d235e0b","readonly":false,"modified":1376753464,"title":"New note","category":"sub-directory","content":"New note","favorite":false,"error":false,"errorType":"","internalPath":"/Notes/sub-directory/New note.md","shareTypes":[0,3,99],"isShared":true}
        """

        let note = try JSONDecoder().decode(Note.self, from: Data(payload.utf8))

        #expect(note.path == "/Notes/sub-directory/New note.md")
        #expect(note.isShared)

        // A kind of share without a named constant keeps its number rather than failing the decoding of the note.
        #expect(note.shareTypes == [.user, .link, ShareType(rawValue: 99)])
    }

    @Test("Share Type Encodes As The Number The Server Sent")
    func shareType() throws {
        let types = try JSONDecoder().decode([ShareType].self, from: Data("[0, 1, 3, 4, 6, 10, 12, 15, 42]".utf8))
        #expect(types == [.user, .group, .link, .email, .federated, .room, .deck, .scienceMesh, ShareType(rawValue: 42)])

        let data = try JSONEncoder().encode(types)
        let array = try #require(try JSONSerialization.jsonObject(with: data) as? [Int])

        // Unlike the enums with named cases, a kind of share has only its number to encode, known or not.
        #expect(array == [0, 1, 3, 4, 6, 10, 12, 15, 42])
        #expect(ShareType.link.description == "link")
        #expect(ShareType(rawValue: 42).description == "42")
    }

    @Test("Note Changes Encode Every Property And No Derived One")
    func noteChanges() throws {
        let note = Note(id: 7, entityTag: "9cf1", title: "Changed", content: "text", modification: Date(timeIntervalSince1970: 1_700_000_000))
        let changes = NoteChanges(changed: [note], unchanged: [8], lastModified: Date(timeIntervalSince1970: 1_700_000_000), entityTag: "c649e503", chunkCursor: "1700000000-1699999999-7", pendingCount: 3)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(changes)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        // The completeness is derived from the cursor alone, so it is not encoded beside it.
        #expect(Set(object.keys) == ["changed", "unchanged", "lastModified", "entityTag", "chunkCursor", "pendingCount"])
        #expect(object["unchanged"] as? [Int] == [8])
        #expect(object["lastModified"] as? Double == 1_700_000_000)
        #expect(object["entityTag"] as? String == "c649e503")
        #expect(object["chunkCursor"] as? String == "1700000000-1699999999-7")
        #expect(object["pendingCount"] as? Int == 3)
    }

    @Test("Complete Note Changes Encode Their Absent Header Values As Null")
    func completeNoteChanges() throws {
        let changes = NoteChanges(changed: [], unchanged: [8])
        let data = try JSONEncoder().encode(changes)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        // Absent values are encoded as null so that the encoded form always has the same keys.
        #expect(changes.isComplete)
        #expect(object["lastModified"] is NSNull)
        #expect(object["entityTag"] is NSNull)
        #expect(object["chunkCursor"] is NSNull)
        #expect(object["pendingCount"] is NSNull)
    }

    @Test("Note Summary Encodes Under Its Property Names")
    func noteSummary() throws {
        let payload = """
        {"id":76,"title":"New note","modified":1376753464,"category":"sub-directory","favorite":false,"readonly":false,"internalPath":"/Notes/sub-directory/New note.md","shareTypes":[0,3],"isShared":true,"error":false,"errorType":"","etag":"be284e00488c61c101ee28309d235e0b"}
        """

        let keys = try encodedKeys(of: NoteSummary.self, from: payload)

        // Neither the server's naming nor the error fields, which a listing without content always sends as no error, may survive a round trip.
        #expect(keys.isDisjoint(with: ["etag", "readonly", "favorite", "modified", "internalPath", "error", "hasError", "errorType", "content"]))
        #expect(keys == ["id", "entityTag", "isReadOnly", "title", "category", "isFavorite", "modification", "path", "isShared", "shareTypes"])
    }

    @Test("Note Summary Without Path And Shares Decodes With Defaults")
    func noteSummaryWithoutPathAndShares() throws {
        let payload = """
        {"id":76,"etag":"be284e00488c61c101ee28309d235e0b","readonly":false,"modified":1376753464,"title":"New note","category":"","favorite":false}
        """

        let summary = try JSONDecoder().decode(NoteSummary.self, from: Data(payload.utf8))

        // A payload written by hand may leave these out, as may one without the error fields, which a summary does not read.
        #expect(summary.path == nil)
        #expect(summary.isShared == false)
        #expect(summary.shareTypes.isEmpty)
        #expect(summary.modification == Date(timeIntervalSince1970: 1_376_753_464))
    }

    @Test("Note Summary Changes Encode Every Property And No Derived One")
    func noteSummaryChanges() throws {
        let summary = NoteSummary(id: 7, entityTag: "9cf1", title: "Changed", modification: Date(timeIntervalSince1970: 1_700_000_000))
        let changes = NoteSummaryChanges(changed: [summary], unchanged: [8], lastModified: Date(timeIntervalSince1970: 1_700_000_000), entityTag: "c649e503", chunkCursor: "1700000000-1699999999-7", pendingCount: 3)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = try encoder.encode(changes)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let changed = try #require(object["changed"] as? [[String: Any]])

        // The same keys as those of note changes, with completeness derived from the cursor alone.
        #expect(Set(object.keys) == ["changed", "unchanged", "lastModified", "entityTag", "chunkCursor", "pendingCount"])
        #expect(changed.first?["entityTag"] as? String == "9cf1")
        #expect(changed.first?["content"] == nil)
        #expect(object["unchanged"] as? [Int] == [8])
        #expect(object["lastModified"] as? Double == 1_700_000_000)
        #expect(object["chunkCursor"] as? String == "1700000000-1699999999-7")
        #expect(object["pendingCount"] as? Int == 3)
    }

    @Test("Complete Note Summary Changes Encode Their Absent Header Values As Null")
    func completeNoteSummaryChanges() throws {
        let changes = NoteSummaryChanges(changed: [], unchanged: [8])
        let data = try JSONEncoder().encode(changes)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(changes.isComplete)
        #expect(object["lastModified"] is NSNull)
        #expect(object["entityTag"] is NSNull)
        #expect(object["chunkCursor"] is NSNull)
        #expect(object["pendingCount"] is NSNull)
    }

    @Test("Collective Encodes Under Its Property Names")
    func collective() throws {
        let payload = """
        {"id":1,"slug":"Cookbook","circleId":"vDOFtMFKA9zMxtLm4ARcNEqfH944PCy","emoji":"\u{1F4D7}","trashTimestamp":null,"pageMode":0,"name":"Cookbook","level":9,"editPermissionLevel":1,"sharePermissionLevel":1,"canEdit":true,"canShare":true,"shareToken":null,"isPageShare":false,"sharePageId":0,"shareEditable":false,"userPageOrder":0,"userShowMembers":true,"userShowRecentPages":true,"userFavoritePages":[],"canLeave":true}
        """

        let keys = try encodedKeys(of: Collective.self, from: payload)

        // Neither the server's own naming nor the fields this library deliberately does not model may survive a round trip.
        #expect(keys.isDisjoint(with: ["circleId", "pageMode", "editPermissionLevel", "sharePermissionLevel", "isPageShare", "sharePageId", "shareEditable", "trashTimestamp", "userPageOrder", "userShowMembers", "userShowRecentPages", "userFavoritePages"]))

        #expect(keys == ["id", "name", "slug", "emoji", "teamId", "level", "canEdit", "canShare", "canLeave", "shareToken"])
    }

    @Test("Collective Page Encodes Under Its Property Names")
    func collectivePage() throws {
        let payload = """
        {"id":116,"slug":"","lastUserId":"admin","lastUserDisplayName":"admin","emoji":null,"subpageOrder":[132],"isFullWidth":false,"tags":[],"trashTimestamp":null,"title":"Landing page","timestamp":1700000000,"size":539,"fileName":"Readme.md","filePath":"","filePathString":"","collectivePath":".Collectives/Cookbook","collectiveNameWithEmoji":null,"parentId":0,"shareToken":null,"linkedPageIds":[]}
        """

        let keys = try encodedKeys(of: CollectivePage.self, from: payload)

        #expect(keys.isDisjoint(with: ["timestamp", "lastUserId", "lastUserDisplayName", "filePathString", "collectiveNameWithEmoji", "trashTimestamp", "shareToken"]))

        // `isLandingPage` is encoded although the server does not send it, because it is part of the model a caller sees.
        #expect(keys == ["id", "title", "slug", "emoji", "fileName", "filePath", "collectivePath", "parentId", "isLandingPage", "modification", "size", "isFullWidth", "tags", "subpageOrder", "linkedPageIds", "lastEditor", "lastEditorDisplayName"])
    }

    @Test("Note Settings Encode Under Their Property Names")
    func notesSettings() throws {
        let payload = """
        {"notesPath":"Notizen","fileSuffix":".md","noteMode":"rich","showHidden":false,"loadRecentOnStartUp":true}
        """

        let keys = try encodedKeys(of: NotesSettings.self, from: payload)

        // The names of the two preferences the server spells differently must not survive a round trip.
        #expect(keys.isDisjoint(with: ["showHidden", "loadRecentOnStartUp"]))
        #expect(keys == ["notesPath", "fileSuffix", "noteMode", "showsHiddenFiles", "loadsRecentNoteOnStartUp"])
    }

    @Test("Note Settings Decode The Preferences Of Newer Releases")
    func notesSettingsPreferences() throws {
        let payload = """
        {"notesPath":"Notizen","fileSuffix":".md","noteMode":"preview","showHidden":true,"loadRecentOnStartUp":false}
        """

        let settings = try JSONDecoder().decode(NotesSettings.self, from: Data(payload.utf8))

        #expect(settings == NotesSettings(notesPath: "Notizen", fileSuffix: ".md", noteMode: .preview, showsHiddenFiles: true, loadsRecentNoteOnStartUp: false))

        let data = try JSONEncoder().encode(settings)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        // The mode encodes as the string the server uses for it.
        #expect(object["noteMode"] as? String == "preview")
    }

    @Test("Note Settings Tolerate An Unknown Mode And Missing Preferences")
    func notesSettingsUnknownMode() throws {
        let payload = """
        {"notesPath":"Notes","fileSuffix":".txt","noteMode":"wysiwyg"}
        """

        let settings = try JSONDecoder().decode(NotesSettings.self, from: Data(payload.utf8))

        // A mode of a future release reads as absent rather than failing the whole lookup, and the preferences older releases do not send read as absent as well.
        #expect(settings.noteMode == nil)
        #expect(settings.showsHiddenFiles == nil)
        #expect(settings.loadsRecentNoteOnStartUp == nil)
        #expect(settings.fileSuffix == ".txt")

        let data = try JSONEncoder().encode(settings)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        // Absent values are encoded as null so that the encoded form always has the same keys.
        #expect(object["noteMode"] is NSNull)
        #expect(object["showsHiddenFiles"] is NSNull)
        #expect(object["loadsRecentNoteOnStartUp"] is NSNull)
    }

    @Test("Navigation Item Encodes Under Its Property Names")
    func navigationItem() throws {
        let payload = """
        {"id":"files","order":0,"href":"/apps/files/","icon":"/apps/files/img/app.svg","type":"link","name":"Files","app":"files","active":false,"unread":0,"classes":"","default":true}
        """

        let keys = try encodedKeys(of: NavigationItem.self, from: payload)

        #expect(keys.isDisjoint(with: ["active", "default"]))
        #expect(keys == ["id", "order", "href", "icon", "type", "name", "app", "isActive", "unread", "classes", "isDefault"])
    }

    @Test("Conversation Encodes Under Its Property Names")
    func conversation() throws {
        let payload = """
        {"id":2,"token":"by9jp6mr","type":6,"name":"Note to self","displayName":"Note to self","description":"A place for your private notes","objectType":"note_to_self","objectId":"admin","participantType":1,"readOnly":0,"hasPassword":false,"hasCall":false,"lastActivity":1700000000,"lastReadMessage":5,"unreadMessages":0,"unreadMention":false,"unreadMentionDirect":false,"isFavorite":true,"notificationLevel":1,"sessionId":"0","permissions":510,"avatarVersion":"Rw2KnG5yXX5AdMzz","isCustomAvatar":true,"isArchived":false,"tagIds":[],"lastMessage":{"id":5,"actorType":"guests","actorId":"system","actorDisplayName":"","timestamp":1700000000,"message":"System created the conversation","messageParameters":[],"systemMessage":"conversation_created","messageType":"system","reactions":{}}}
        """

        let keys = try encodedKeys(of: Conversation.self, from: payload)

        // The server sends far more about a conversation than is modelled, so what matters here is that none of it leaks into the encoded form.
        #expect(keys.isDisjoint(with: ["name", "description", "objectType", "objectId", "participantType", "readOnly", "isFavorite", "isCustomAvatar", "permissions", "tagIds"]))
        #expect(keys == ["id", "token", "type", "displayName", "avatarVersion", "lastActivity", "unreadMessages", "unreadMention", "lastMessage"])
    }

    @Test("Conversation Kind Encodes As Its Case Name")
    func conversationType() throws {
        let payload = """
        {"id":2,"token":"by9jp6mr","type":6,"displayName":"Note to self","lastActivity":1700000000,"unreadMessages":0,"unreadMention":false,"avatarVersion":"00000000"}
        """

        let conversation = try JSONDecoder().decode(Conversation.self, from: Data(payload.utf8))
        let data = try JSONEncoder().encode(conversation)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        // The raw number the server sends says nothing on its own, so the encoded form carries the name of the case instead.
        #expect(object["type"] as? String == "noteToSelf")
    }

    @Test("Unknown Conversation Kind Encodes As The Number The Server Sent")
    func unknownConversationType() throws {
        let payload = """
        {"id":9,"token":"aaaabbbb","type":99,"displayName":"From the future","lastActivity":1700000000,"unreadMessages":0,"unreadMention":false,"avatarVersion":"00000000"}
        """

        let conversation = try JSONDecoder().decode(Conversation.self, from: Data(payload.utf8))
        let data = try JSONEncoder().encode(conversation)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        // A kind this library cannot name has no name to encode, so the raw value survives rather than being lost.
        #expect(object["type"] as? Int == 99)
    }

    @Test("Membership Level Encodes As Its Case Name")
    func membershipLevel() throws {
        let levels = try JSONDecoder().decode([MembershipLevel].self, from: Data("[9, 42]".utf8))
        #expect(levels == [.owner, .other(42)])

        let data = try JSONEncoder().encode(levels)
        let array = try #require(try JSONSerialization.jsonObject(with: data) as? [Any])

        // The raw number the server sends says nothing on its own, so a known level encodes as the name of its case, while a level this library cannot name keeps the number rather than losing it.
        #expect(array.first as? String == "owner")
        #expect(array.last as? Int == 42)
    }

    @Test("Nested Activity Models Encode Under Their Property Names")
    func nestedActivityModels() throws {
        let payload = """
        {"activity_id":3,"app":"files","type":"file_created","user":"admin","subject":"You created Readme.md","subject_rich":["You created {file}",{"file":{"type":"file","id":"72","name":"Readme.md","path":"Readme.md","link":"http://localhost/f/72","mimetype":"text/markdown"}}],"message":"","message_rich":["",[]],"object_type":"files","object_id":72,"object_name":"/Readme.md","objects":{"72":"/Readme.md"},"link":"","icon":"","datetime":"2023-11-14T22:13:20+00:00","previews":[{"link":"http://localhost/f/72","source":"http://localhost/core/preview","mimeType":"text/markdown","isMimeTypeIcon":false,"fileId":72,"view":"files","filename":"Readme.md","filePath":"/admin/files/Readme.md"}]}
        """

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let item = try decoder.decode(ActivityItem.self, from: Data(payload.utf8))

        let data = try JSONEncoder().encode(item)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        // The whole document has to read consistently, so the nested models must not fall back to the server's naming either.
        let richText = try #require(object["subjectRich"] as? [String: Any])
        #expect(Set(richText.keys) == ["template", "parameters"])

        let parameters = try #require(richText["parameters"] as? [String: Any])
        let richObject = try #require(parameters["file"] as? [String: Any])
        #expect(Set(richObject.keys) == ["type", "id", "name", "path", "link", "other"])

        let preview = try #require((object["previews"] as? [[String: Any]])?.first)
        #expect(Set(preview.keys) == ["link", "source", "mimeType", "isMimeTypeIcon", "fileId", "view", "fileName", "filePath"])
    }
}
