// SPDX-FileCopyrightText: 2025 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// Represents a Nextcloud instance to interact with.
/// See ``Server`` for an implementation which is ready for use.
///
/// The requirements carry one-line abstracts only.
/// Their full documentation lives on the corresponding methods of ``Server``.
/// The protocol is internal: a downstream project fakes ``Requesting`` instead and tests against the real ``Server``.
///
protocol Serving: Sendable {
    ///
    /// Download a file or a directory including its contents from the server to the local file system.
    ///
    func download(_ source: String, to destination: URL, force: Bool) async throws

    ///
    /// Upload a file or a directory including its contents from the local file system to the server.
    ///
    func upload(_ source: URL, to destination: String, force: Bool, chunkSize: Int) async throws

    ///
    /// Returns items in the given path.
    ///
    func enumerate(at path: String, recursively: Bool) async throws -> AsyncThrowingStream<Item, Error>

    ///
    /// A convenience wrapper that aggregates all items first before returning.
    ///
    func enumerate(at path: String, recursively: Bool) async throws -> [Item]

    ///
    /// Retrieve the information about a single specific item itself.
    ///
    func info(_ path: String) async throws -> Item

    ///
    /// Create a new directory at the given remote path.
    ///
    func createDirectory(_ path: String) async throws

    ///
    /// Delete a remote item.
    ///
    func delete(_ path: String) async throws

    ///
    /// Relocate (move and/or rename) a remote file or directory to another remote path on the server.
    ///
    func move(_ source: String, to destination: String, overwrite: Bool) async throws

    ///
    /// List the items currently in the user's trash bin.
    ///
    func trash() async throws -> [TrashItem]

    ///
    /// Restore a trashed item back to its original location.
    ///
    func restore(_ id: String) async throws

    ///
    /// Restore a trashed item back to its original location.
    ///
    func restore(_ item: TrashItem) async throws

    ///
    /// Permanently empty the entire trash bin.
    ///
    func emptyTrash() async throws

    ///
    /// Set up a URL request specifically for Nextcloud OCS API interaction.
    ///
    func makeOCSRequest(for path: String, method: Method, queryItems: [URLQueryItem]) throws -> URLRequest

    ///
    /// Set up a URL request specifically for the REST API of a server app which is not reachable through OCS.
    ///
    func makeAppRequest(for path: String, method: Method, queryItems: [URLQueryItem]) throws -> URLRequest

    ///
    /// Set up a URL request specifically for WebDAV interaction.
    ///
    func makeWebDAVRequest(for path: String, method: Method) throws -> URLRequest

    ///
    /// Fetch the capabilities advertised by the server.
    ///
    func capabilities() async throws -> CapabilitySet

    ///
    /// List the providers of the server's unified search, such as files, Talk messages or notes.
    ///
    func searchProviders() async throws -> [SearchProvider]

    ///
    /// Search one provider of the server's unified search by a term.
    ///
    func search(_ term: String, in provider: String, limit: Int) async throws -> [SearchResult]

    ///
    /// List the kinds of AI tasks the server can run for the authenticated user.
    ///
    func taskTypes() async throws -> [TaskType]

    ///
    /// Schedule a task of the server's AI task processing for the authenticated user.
    ///
    func scheduleTask(ofType type: String, input: [String: TaskValue], appId: String, customId: String?, includeWatermark: Bool) async throws -> ProcessingTask

    ///
    /// Report on a task of the server's AI task processing.
    ///
    func task(_ id: Int) async throws -> ProcessingTask

    ///
    /// Cancel a task of the server's AI task processing which has not ended yet.
    ///
    func cancelTask(_ id: Int) async throws

    ///
    /// Delete a task of the server's AI task processing.
    ///
    func deleteTask(_ id: Int) async throws

    ///
    /// Download an input or output file of a task of the server's AI task processing.
    ///
    func downloadTaskFile(_ fileId: Int, ofTask taskId: Int, to destination: URL, force: Bool) async throws -> String

    ///
    /// List the chat sessions of Nextcloud Assistant the authenticated user has.
    ///
    func assistantSessions() async throws -> [AssistantSession]

    ///
    /// Create a chat session of Nextcloud Assistant for the authenticated user.
    ///
    func createAssistantSession(title: String?) async throws -> AssistantSession

    ///
    /// Change the title or the memory setting of a chat session of Nextcloud Assistant.
    ///
    func updateAssistantSession(_ id: Int, title: String?, isRemembered: Bool?) async throws

    ///
    /// Delete a chat session of Nextcloud Assistant together with all its messages.
    ///
    func deleteAssistantSession(_ id: Int) async throws

    ///
    /// Find the chat sessions of Nextcloud Assistant with messages containing a text.
    ///
    func searchAssistantMessages(_ query: String) async throws -> [AssistantSearchMatch]

    ///
    /// Load messages of a chat session of Nextcloud Assistant.
    ///
    func assistantMessages(inSession sessionId: Int, limit: Int, skippingNewest skipped: Int) async throws -> [AssistantMessage]

    ///
    /// Load one message of a chat session of Nextcloud Assistant.
    ///
    func assistantMessage(_ id: Int, inSession sessionId: Int) async throws -> AssistantMessage

    ///
    /// Add a message of the user to a chat session of Nextcloud Assistant.
    ///
    func sendAssistantMessage(_ content: String, attachments: [AssistantAttachment], toSession sessionId: Int) async throws -> AssistantMessage

    ///
    /// Delete one message of a chat session of Nextcloud Assistant.
    ///
    func deleteAssistantMessage(_ id: Int, inSession sessionId: Int) async throws

    ///
    /// Ask Nextcloud Assistant to answer the latest message of the user in a chat session.
    ///
    func requestAssistantReply(inSession sessionId: Int) async throws -> Int

    ///
    /// Report on an answer requested with ``requestAssistantReply(inSession:)``.
    ///
    func assistantReply(forTask taskId: Int, inSession sessionId: Int) async throws -> AssistantReply

    ///
    /// Tell what a chat session of Nextcloud Assistant waits for: a running answer, or actions the user has to confirm.
    ///
    func assistantSessionState(_ sessionId: Int) async throws -> AssistantSessionState

    ///
    /// Confirm or reject all actions Context Agent waits for in a chat session of Nextcloud Assistant.
    ///
    func answerAssistantActions(confirming: Bool, inSession sessionId: Int) async throws -> Int

    ///
    /// Upload a local file for Nextcloud Assistant and return the identifier to attach it to a message with.
    ///
    func uploadAssistantFile(_ source: URL, fileName: String?) async throws -> AssistantUpload

    ///
    /// Upload bytes already in memory for Nextcloud Assistant and return the identifier to attach them to a message with.
    ///
    func uploadAssistantFile(_ data: Data, fileName: String) async throws -> AssistantUpload

    ///
    /// Download a file attached to a message of a chat session of Nextcloud Assistant.
    ///
    func downloadAssistantAttachment(_ attachment: AssistantAttachment, of message: AssistantMessage, to destination: URL, force: Bool) async throws -> AssistantFile

    ///
    /// Fetch the apps navigation entries the server advertises for the authenticated user.
    ///
    func navigation() async throws -> [NavigationItem]

    ///
    /// Fetch the identifier and the display name of the account this server authenticates as.
    ///
    func currentUser() async throws -> User

    ///
    /// List the notifications currently queued for the authenticated user.
    ///
    func notifications() async throws -> [NotificationItem]

    ///
    /// List the Nextcloud Talk conversations the authenticated user takes part in.
    ///
    func conversations() async throws -> [Conversation]

    ///
    /// Retrieve the image of a single Nextcloud Talk conversation.
    ///
    func conversationAvatar(_ token: String, darkTheme: Bool) async throws -> ConversationAvatar

    ///
    /// Load the latest messages of a Nextcloud Talk conversation.
    ///
    func messages(ofConversation token: String, limit: Int) async throws -> [ChatMessage]

    ///
    /// Search the users of the server whose name or identifier matches the given term.
    ///
    func searchUsers(_ term: String) async throws -> [User]

    ///
    /// Start a one-to-one Nextcloud Talk conversation with the given user, or find the one which already exists.
    ///
    func createConversation(with userId: String) async throws -> Conversation

    ///
    /// Send a chat message into a Nextcloud Talk conversation as the authenticated user.
    ///
    func sendMessage(_ message: String, toConversation token: String) async throws

    ///
    /// Send a local file into a Nextcloud Talk conversation as the authenticated user, optionally with a caption.
    ///
    func sendFile(_ source: URL, toConversation token: String, caption: String?) async throws

    ///
    /// Retrieve the avatar of a single Nextcloud user.
    ///
    func userAvatar(_ userId: String, size: AvatarSize, darkTheme: Bool) async throws -> UserAvatar

    ///
    /// List the collectives the authenticated user is a member of.
    ///
    func collectives() async throws -> [Collective]

    ///
    /// List the metadata of the pages within a single collective.
    ///
    func pages(inCollective collectiveId: Int) async throws -> [CollectivePage]

    ///
    /// List all notes of the authenticated user.
    ///
    func notes() async throws -> [Note]

    ///
    /// List the notes of the authenticated user which changed since a given moment, together with the identifiers of those which did not.
    ///
    func notes(changedSince: Date) async throws -> NoteChanges

    ///
    /// List the notes of the authenticated user which changed since a given moment, unless the answer would be the same as the one a given entity tag was taken from.
    ///
    func notes(changedSince: Date, ifChangedFrom entityTag: String) async throws -> NoteChanges?

    ///
    /// Retrieve one chunk of the notes of the authenticated user which changed since a given moment, either the first one of a pass or the one following a given cursor.
    ///
    func notes(changedSince: Date, chunkSize: Int, continuingAfter cursor: String?) async throws -> NoteChanges

    ///
    /// Retrieve the first chunk of the notes of the authenticated user which changed since a given moment, unless the answer would be the same as the one a given entity tag was taken from.
    ///
    func notes(changedSince: Date, chunkSize: Int, ifChangedFrom entityTag: String) async throws -> NoteChanges?

    ///
    /// Retrieve every chunk of one pass over the notes of the authenticated user which changed since a given moment, in order, as a stream.
    ///
    func noteChunks(changedSince: Date, chunkSize: Int) -> AsyncThrowingStream<NoteChanges, Error>

    ///
    /// List the notes of the authenticated user which changed since a given moment without their text, together with the identifiers of those which did not.
    ///
    func noteSummaries(changedSince: Date) async throws -> NoteSummaryChanges

    ///
    /// List the notes of the authenticated user which changed since a given moment without their text, unless the answer would be the same as the one a given entity tag was taken from.
    ///
    func noteSummaries(changedSince: Date, ifChangedFrom entityTag: String) async throws -> NoteSummaryChanges?

    ///
    /// Retrieve one chunk of the notes of the authenticated user which changed since a given moment without their text, either the first one of a pass or the one following a given cursor.
    ///
    func noteSummaries(changedSince: Date, chunkSize: Int, continuingAfter cursor: String?) async throws -> NoteSummaryChanges

    ///
    /// Retrieve the first chunk of the notes of the authenticated user which changed since a given moment without their text, unless the answer would be the same as the one a given entity tag was taken from.
    ///
    func noteSummaries(changedSince: Date, chunkSize: Int, ifChangedFrom entityTag: String) async throws -> NoteSummaryChanges?

    ///
    /// Retrieve every chunk of one pass over the notes of the authenticated user which changed since a given moment without their text, in order, as a stream.
    ///
    func noteSummaryChunks(changedSince: Date, chunkSize: Int) -> AsyncThrowingStream<NoteSummaryChanges, Error>

    ///
    /// Retrieve a single note of the authenticated user by its identifier.
    ///
    func note(_ id: Int) async throws -> Note

    ///
    /// Retrieve a single note of the authenticated user by its identifier, unless it is still the one a given entity tag was taken from.
    ///
    func note(_ id: Int, ifChangedFrom entityTag: String) async throws -> Note?

    ///
    /// Create a note for the authenticated user and return it as the server stored it.
    ///
    func createNote(title: String, category: String, content: String, modification: Date?, isFavorite: Bool) async throws -> Note

    ///
    /// Change a note of the authenticated user and return it as the server stored it, optionally only if it is still the one a given entity tag was taken from.
    ///
    func updateNote(_ id: Int, title: String?, category: String?, content: String?, modification: Date?, isFavorite: Bool?, ifMatching entityTag: String?) async throws -> Note

    ///
    /// Delete a note of the authenticated user.
    ///
    func deleteNote(_ id: Int) async throws

    ///
    /// Retrieve a file a note refers to, such as an image embedded into it, into memory.
    ///
    func attachment(at path: String, ofNote noteId: Int) async throws -> NoteAttachment

    ///
    /// Retrieve a file a note refers to, such as an image embedded into it, into a local file.
    ///
    func downloadAttachment(at path: String, ofNote noteId: Int, to destination: URL, force: Bool) async throws -> NoteAttachmentFile

    ///
    /// Attach a local file to a note of the authenticated user and return the path the server stored it at.
    ///
    func addAttachment(_ source: URL, toNote noteId: Int, fileName: String?) async throws -> String

    ///
    /// Attach the given bytes as a file to a note of the authenticated user and return the path the server stored it at.
    ///
    func addAttachment(_ data: Data, toNote noteId: Int, fileName: String) async throws -> String

    ///
    /// Delete a file attached to a note of the authenticated user.
    ///
    func deleteAttachment(at path: String, ofNote noteId: Int) async throws

    ///
    /// Look up the settings the notes app keeps for the authenticated user.
    ///
    func notesSettings() async throws -> NotesSettings

    ///
    /// Change the settings the notes app keeps for the authenticated user and return them as the server stored them.
    ///
    func updateNotesSettings(notesPath: String?, fileSuffix: String?, noteMode: NoteMode?, showsHiddenFiles: Bool?, loadsRecentNoteOnStartUp: Bool?) async throws -> NotesSettings

    ///
    /// Retrieve one page of the activity stream the server records for the authenticated user.
    ///
    func activities(filter: String, since: Int, limit: Int, sort: ActivitySort, previews: Bool, objectType: String?, objectId: String?) async throws -> ActivityPage

    ///
    /// List the filters the server offers to narrow the activity stream down with.
    ///
    func activityFilters() async throws -> [ActivityFilter]

    ///
    /// Observe server-side changes, preferring the `notify_push` WebSocket when the server advertises it and falling back to polling otherwise.
    ///
    func events(_ options: ServerEventOptions) -> AsyncThrowingStream<ServerEvent, Error>

    ///
    /// Fetch the status of the server, including whether it is installed and in maintenance, without credentials.
    ///
    func status() async throws -> ServerStatus

    ///
    /// Begin a login flow, which yields an app password once the user granted access in a browser.
    ///
    func login() async throws -> LoginFlow

    ///
    /// Check once whether the user completed a login flow, returning `nil` while it is pending.
    ///
    func poll(_ flow: LoginFlow) async throws -> LoginResult?

    ///
    /// Poll a login flow until the user grants it or the deadline elapses, returning the granted credentials.
    ///
    func awaitGrant(of flow: LoginFlow, interval: TimeInterval, deadline: TimeInterval) async throws -> LoginResult

    ///
    /// Exchange the one-time token this ``Server`` authenticates with for a permanent app password.
    ///
    func exchangeOneTimeToken() async throws -> String

    ///
    /// Delete the app password this ``Server`` is currently authenticating with, ending the account's session on the server side.
    ///
    func deleteAppPassword() async throws

    ///
    /// Ask whether the client has to delete everything it stored for the account.
    ///
    func isWipeRequested() async throws -> Bool

    ///
    /// Tell the server that the client deleted everything it stored for the account.
    ///
    func confirmWipe() async throws -> Bool
}
