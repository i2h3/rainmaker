// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import RainmakerTestServerTags
import Testing

///
/// Server capabilities related tests.
///
@Suite("Capabilities") struct CapabilitiesTests: ServerTesting {
    ///
    /// A capability the server never advertises, used to verify a lookup yields `nil`.
    ///
    struct NeverPresent: Capability {
        static let key = "no-such-capability"
        let value: String
    }

    ///
    /// A minimal capability rooted in the `files` object, which anonymous clients see only from Nextcloud 35 on.
    ///
    struct Files: Capability {
        static let key = "files"
        let undelete: Bool?
    }

    @Test("Authenticated Fetch", arguments: ServerVersion.allCases)
    func fetchAuthenticated(_ serverVersion: ServerVersion) async throws {
        let server = try makeServer(serverVersion: serverVersion)
        let capabilities = try await server.capabilities()

        let theming = try #require(try capabilities.get(Theming.self))
        #expect(theming.name == "Nextcloud")
        #expect(theming.productName == "Nextcloud")
        #expect(theming.color == "#00679e")
        // Verify the hyphenated keys map correctly.
        #expect(theming.colorText == "#ffffff")
        #expect(theming.backgroundPlain == false)
        #expect(theming.backgroundDefault)
        // The server sends the address from Nextcloud 34 on, empty while the administrator has set none.
        #expect(theming.privacyUrl == (capabilities.version.major >= 34 ? "" : nil))

        #expect(try capabilities.get(NeverPresent.self) == nil)
        #expect(capabilities.contains(Files.self))

        let trashing = try #require(try capabilities.get(Trashing.self))
        #expect(trashing.undelete == true)
        #expect(trashing.deleteFromTrash == true)

        // Chunked uploads are advertised inside the same `files` object the trash bin flags live in, with the limits every supported release ships by default.
        let chunkedUpload = try #require(try capabilities.get(ChunkedUpload.self))
        #expect(chunkedUpload.isSupported == true)
        #expect(chunkedUpload.maxSize == 104_857_600)
        #expect(chunkedUpload.maxParallelCount == 5)

        // So are the rules for names. Nextcloud 35 also lists the line break, which is forbidden as a control character everywhere.
        let naming = try #require(try capabilities.get(FileNaming.self))
        #expect(naming.forbiddenNames == [".htaccess"])
        #expect(naming.forbiddenBasenames == [])
        #expect(naming.forbiddenCharacters == (capabilities.version.major >= 35 ? ["\\", "/", "\n"] : ["\\", "/"]))
        #expect(naming.forbiddenExtensions == [".filepart", ".part"])
        #expect(naming.isWindowsCompatible == (capabilities.version.major >= 32 ? false : nil))
        #expect(naming.violation(for: "Readme.md") == nil)
        #expect(naming.violation(for: ".htaccess") == .forbiddenName(".htaccess"))

        let notifications = try #require(try capabilities.get(Notifications.self))
        #expect(notifications.ocsEndpoints?.contains("list") == true)
        #expect(notifications.push?.contains("devices") == true)
        #expect(notifications.adminNotifications == ["ocs", "cli"])
        #expect(capabilities.contains(Notifications.self))

        let activity = try #require(try capabilities.get(Activity.self))
        #expect(activity.apiV2?.contains("rich-strings") == true)
        #expect(activity.apiV2?.contains("previews") == true)
        #expect(activity.apiV2?.contains("filters-api") == true)
        #expect(capabilities.contains(Activity.self))

        // The notes app is not part of a Nextcloud installation and is installed on the recording containers on demand, which is why its capability is here at all.
        let notes = try #require(try capabilities.get(Notes.self))
        #expect(notes.apiVersion?.isEmpty == false)
        #expect(notes.version?.isEmpty == false)
        #expect(notes.notesPath?.isEmpty == false)
        #expect(notes.isSupported)
        #expect(capabilities.contains(Notes.self))

        // Whichever release the app store hands this server version, the attachment behaviours tied to it agree with each other, because both arrived with the same release.
        #expect(notes.storesAttachmentsPerNote == notes.supportsAttachmentDeletion)

        // Talk is likewise installed on the recording containers on demand. Its features are named flags rather than an API version, because it versions its endpoints in their paths instead.
        let talk = try #require(try capabilities.get(Talk.self))
        #expect(talk.version?.isEmpty == false)
        #expect(talk.features?.isEmpty == false)
        #expect(talk.localFeatures?.isEmpty == false)
        #expect(talk.supports("conversation-v4"))
        #expect(talk.supports("no-such-talk-feature") == false)
        #expect(capabilities.contains(Talk.self))

        // The folders per conversation which sending a file needs arrived with Talk 24, and older releases do not advertise the flag at all. The release of the app rather than of the server decides, because the app store hands each server its own one.
        let talkMajorVersion = try #require(talk.version.flatMap { Int($0.prefix { $0 != "." }) })
        #expect(talk.storesAttachmentsPerConversation == (talkMajorVersion >= 24))

        #expect(capabilities.version.string == serverVersion.rawValue)
        #expect(capabilities.version.major > 0)
    }

    @Test("Unauthenticated Fetch", arguments: ServerVersion.allCases)
    func fetchUnauthenticated(_ serverVersion: ServerVersion) async throws {
        let server = try makeServer(user: nil, password: nil, serverVersion: serverVersion)
        let capabilities = try await server.capabilities()

        // Theming is exposed to anonymous clients, the notifications and activity capabilities are not. The files capability is from Nextcloud 35 on, but only with the names it forbids and without the trash bin and the chunked upload.
        _ = try #require(try capabilities.get(Theming.self))
        #expect(capabilities.contains(Files.self) == (capabilities.version.major >= 35))
        #expect(try capabilities.get(Trashing.self)?.undelete == nil)
        #expect(try capabilities.get(ChunkedUpload.self)?.isSupported == nil)
        #expect(try capabilities.get(FileNaming.self)?.forbiddenNames == (capabilities.version.major >= 35 ? [".htaccess"] : nil))
        #expect(try capabilities.get(Notifications.self) == nil)
        #expect(capabilities.contains(Notifications.self) == false)
        #expect(try capabilities.get(Activity.self) == nil)
        #expect(capabilities.contains(Activity.self) == false)
        #expect(try capabilities.get(Notes.self) == nil)
        #expect(capabilities.contains(Notes.self) == false)

        // Talk is the exception: unlike every other app covered here it advertises itself to anonymous clients as well, so its presence says the app is installed rather than that this client may use it.
        let talk = try #require(try capabilities.get(Talk.self))
        #expect(talk.supports("conversation-v4"))
        #expect(capabilities.contains(Talk.self))

        // The flag is part of what Talk shows anonymous clients too, so it reads the same as for an authenticated one.
        let talkMajorVersion = try #require(talk.version.flatMap { Int($0.prefix { $0 != "." }) })
        #expect(talk.storesAttachmentsPerConversation == (talkMajorVersion >= 24))

        #expect(capabilities.version.string == serverVersion.rawValue)
    }
}
