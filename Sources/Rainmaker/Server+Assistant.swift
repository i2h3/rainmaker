// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

public extension Server {
    ///
    /// List the chat sessions of Nextcloud Assistant the authenticated user has, which Assistant's web interface shows in its sidebar.
    ///
    /// Nextcloud Assistant is not part of a Nextcloud installation and has to be installed separately, which the ``Assistant`` capability tells in advance. Sessions created for assignments, which Assistant runs on a schedule, are not included.
    ///
    /// - Returns: The sessions, the most recently created one first.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/appUnavailable(app:)`` when the Assistant app is not available on the server or when the account may not use it.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server answers with something other than a list of sessions.
    ///     - Any other error that might occur during retrieval.
    ///
    func assistantSessions() async throws -> [AssistantSession] {
        try requireCredentials()
        logger.debug("Fetching the Assistant chat sessions...")

        let request = try makeOCSRequest(for: "apps/assistant/chat/sessions", method: .get, queryItems: [URLQueryItem(name: "isAssignment", value: "false")])
        let data = try await assistantResponse(for: request)

        return try decodePayload([AssistantSession].self, from: data, describing: "a list of chat sessions")
    }

    ///
    /// Create a chat session of Nextcloud Assistant for the authenticated user.
    ///
    /// Assistant's web interface can change the title later, see the warning on ``AssistantSession``. A session created without a title gets one from the server only when its first message is a voice message, and reliably only with Assistant 4.2.0 or newer.
    ///
    /// - Parameters:
    ///     - title: The title of the new session, or `nil` to leave it without one.
    ///
    /// - Returns: The created session.
    ///
    /// - Throws: The same errors as ``assistantSessions()``.
    ///
    func createAssistantSession(title: String? = nil) async throws -> AssistantSession {
        try requireCredentials()
        logger.debug("Creating an Assistant chat session...")

        let request = try makeOCSRequest(for: "apps/assistant/chat/sessions", method: .post, jsonBody: AssistantSessionRequest(title: title, isRemembered: nil))
        let data = try await assistantResponse(for: request)

        return try decodePayload(AssistantSessionResponse.self, from: data, describing: "the created chat session").session
    }

    ///
    /// Change the title or the memory setting of a chat session of Nextcloud Assistant, leaving what is `nil` as it is.
    ///
    /// - Parameters:
    ///     - id: The ``AssistantSession/id`` of the session.
    ///     - title: The new title, or `nil` to keep the current one.
    ///     - isRemembered: Whether Assistant carries insights from the session into all other sessions, or `nil` to keep the current setting.
    ///
    /// - Throws:
    ///     - ``RainmakerError/notFound`` when the user has no session with this identifier.
    ///     - The same errors as ``assistantSessions()`` otherwise.
    ///
    func updateAssistantSession(_ id: Int, title: String? = nil, isRemembered: Bool? = nil) async throws {
        try requireCredentials()
        logger.debug("Updating Assistant chat session \(id)...")

        let request = try makeOCSRequest(for: "apps/assistant/chat/sessions/\(id)", method: .put, jsonBody: AssistantSessionRequest(title: title, isRemembered: isRemembered))
        _ = try await assistantResponse(for: request)
    }

    ///
    /// Delete a chat session of Nextcloud Assistant together with all its messages.
    ///
    /// Files attached to the messages stay in the user's files.
    ///
    /// - Parameters:
    ///     - id: The ``AssistantSession/id`` of the session.
    ///
    /// - Throws: The same errors as ``assistantSessions()``.
    ///
    func deleteAssistantSession(_ id: Int) async throws {
        try requireCredentials()
        logger.debug("Deleting Assistant chat session \(id)...")

        let request = try makeOCSRequest(for: "apps/assistant/chat/sessions/\(id)", method: .delete)
        _ = try await assistantResponse(for: request)
    }

    ///
    /// The fewest characters, counted as Unicode scalars after trimming white space, a query of ``searchAssistantMessages(_:)`` needs.
    ///
    static let minimumAssistantSearchLength = 3

    ///
    /// Find the chat sessions of Nextcloud Assistant with messages containing a text, as the search field of Assistant's web interface does.
    ///
    /// The server compares the text with the content of the user's and Assistant's messages, ignoring case, but not with the titles of the sessions. Sessions created for assignments are not searched. Nextcloud Assistant offers the search from release 4.3.0 on, and an older release answers as if the app were missing.
    ///
    /// - Parameters:
    ///     - query: The text to search for, at least ``minimumAssistantSearchLength`` characters long after trimming white space.
    ///
    /// - Returns: One match for each session with matching messages, in no particular order.
    ///
    /// - Throws:
    ///     - ``RainmakerError/unexpectedStatus(code:)`` with `400` when the query is too short.
    ///     - ``RainmakerError/appUnavailable(app:)`` when the Assistant app is not available on the server or is older than 4.3.0.
    ///     - The same errors as ``assistantSessions()`` otherwise.
    ///
    func searchAssistantMessages(_ query: String) async throws -> [AssistantSearchMatch] {
        try requireCredentials()
        logger.debug("Searching the messages of the Assistant chat sessions...")

        let request = try makeOCSRequest(for: "apps/assistant/chat/search", method: .get, queryItems: [URLQueryItem(name: "query", value: query), URLQueryItem(name: "isAssignment", value: "false")])
        let data = try await assistantResponse(for: request)

        return try decodePayload([AssistantSearchMatch].self, from: data, describing: "a list of search matches")
    }

    ///
    /// Load a page of the messages of a chat session of Nextcloud Assistant, by default the newest ones.
    ///
    /// The server skips the `skipped` newest messages and returns the `limit` newest of the remaining ones, ordered oldest first so that a page can be shown as it comes. Loading older messages means passing the number of messages already loaded as `skipped`.
    ///
    /// - Parameters:
    ///     - sessionId: The ``AssistantSession/id`` of the session.
    ///     - limit: The most messages to return.
    ///     - skipped: How many of the newest messages to skip.
    ///
    /// - Returns: The messages, oldest first.
    ///
    /// - Throws:
    ///     - ``RainmakerError/notFound`` when the user has no session with this identifier.
    ///     - The same errors as ``assistantSessions()`` otherwise.
    ///
    func assistantMessages(inSession sessionId: Int, limit: Int = 20, skippingNewest skipped: Int = 0) async throws -> [AssistantMessage] {
        try requireCredentials()
        logger.debug("Fetching \(limit) messages of Assistant chat session \(sessionId)...")

        let queryItems = [URLQueryItem(name: "sessionId", value: "\(sessionId)"), URLQueryItem(name: "limit", value: "\(limit)"), URLQueryItem(name: "cursor", value: "\(skipped)")]
        let request = try makeOCSRequest(for: "apps/assistant/chat/messages", method: .get, queryItems: queryItems)
        let data = try await assistantResponse(for: request)

        return try decodePayload([AssistantMessage].self, from: data, describing: "a list of chat messages")
    }

    ///
    /// Load one message of a chat session of Nextcloud Assistant, for example to pick up the transcript the server wrote into a voice message.
    ///
    /// - Parameters:
    ///     - id: The ``AssistantMessage/id`` of the message.
    ///     - sessionId: The ``AssistantSession/id`` of the session it belongs to.
    ///
    /// - Throws:
    ///     - ``RainmakerError/notFound`` when the session or the message does not exist.
    ///     - The same errors as ``assistantSessions()`` otherwise.
    ///
    func assistantMessage(_ id: Int, inSession sessionId: Int) async throws -> AssistantMessage {
        try requireCredentials()
        logger.debug("Fetching message \(id) of Assistant chat session \(sessionId)...")

        let request = try makeOCSRequest(for: "apps/assistant/chat/sessions/\(sessionId)/messages/\(id)", method: .get)
        let data = try await assistantResponse(for: request)

        return try decodePayload(AssistantMessage.self, from: data, describing: "a chat message")
    }

    ///
    /// Add a message of the user to a chat session of Nextcloud Assistant, without asking for an answer yet.
    ///
    /// Ask for the answer with ``requestAssistantReply(inSession:)`` afterwards. A voice message is sent with empty `content` and the uploaded recording as an ``AssistantAttachmentType/audio`` attachment.
    ///
    /// Unlike Assistant's web interface, this never asks the server to rename the session after the message.
    ///
    /// - Parameters:
    ///     - content: The text of the message.
    ///     - attachments: The files to attach. A recording has to be the first one. Assistant reads other files only when ``taskTypes()`` lists `core:text2text:multimodal-chatwithtools`, or with Context Agent installed `core:contextagent:multimodal-interaction`, and otherwise answers the text without them and without an error.
    ///     - sessionId: The ``AssistantSession/id`` of the session.
    ///
    /// - Returns: The stored message.
    ///
    /// - Throws:
    ///     - ``RainmakerError/notFound`` when the user has no session with this identifier.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` with `400` when the server refuses the message, for example because its text is longer than 64,000 bytes in UTF-8.
    ///     - The same errors as ``assistantSessions()`` otherwise.
    ///
    func sendAssistantMessage(_ content: String, attachments: [AssistantAttachment] = [], toSession sessionId: Int) async throws -> AssistantMessage {
        try requireCredentials()
        logger.debug("Sending a message to Assistant chat session \(sessionId)...")

        let body = AssistantMessageRequest(sessionId: sessionId, role: .human, content: content, attachments: attachments)
        let request = try makeOCSRequest(for: "apps/assistant/chat/new_message", method: .put, jsonBody: body)
        let data = try await assistantResponse(for: request)

        return try decodePayload(AssistantMessage.self, from: data, describing: "the stored chat message")
    }

    ///
    /// Delete one message of a chat session of Nextcloud Assistant.
    ///
    /// - Parameters:
    ///     - id: The ``AssistantMessage/id`` of the message.
    ///     - sessionId: The ``AssistantSession/id`` of the session it belongs to.
    ///
    /// - Throws:
    ///     - ``RainmakerError/notFound`` when the user has no session with this identifier. A missing message is not reported.
    ///     - The same errors as ``assistantSessions()`` otherwise.
    ///
    func deleteAssistantMessage(_ id: Int, inSession sessionId: Int) async throws {
        try requireCredentials()
        logger.debug("Deleting message \(id) of Assistant chat session \(sessionId)...")

        let queryItems = [URLQueryItem(name: "messageId", value: "\(id)"), URLQueryItem(name: "sessionId", value: "\(sessionId)")]
        let request = try makeOCSRequest(for: "apps/assistant/chat/delete_message", method: .delete, queryItems: queryItems)
        _ = try await assistantResponse(for: request)
    }

    ///
    /// Ask Nextcloud Assistant to answer the latest message of the user in a chat session.
    ///
    /// The answer is generated by a task processing task in the background, whose identifier this returns, and ``assistantReply(forTask:inSession:)`` reports on it. Which task type answers is up to the server: one of Context Agent's when that app is installed, otherwise ``TaskType/audioToAudioChat`` for a voice message and a chat task type for text.
    ///
    /// Keep the returned identifier for as long as the answer is pending, because ``assistantSessionState(_:)`` finds a pending answer to typed text again, but not one to a voice message.
    ///
    /// When actions of Context Agent wait for a confirmation, this rejects them, even without a new message of the user. Only ``answerAssistantActions(confirming:inSession:)`` confirms them.
    ///
    /// - Parameters:
    ///     - sessionId: The ``AssistantSession/id`` of the session.
    ///
    /// - Returns: The identifier of the task generating the answer.
    ///
    /// - Throws:
    ///     - ``RainmakerError/notFound`` when the user has no session with this identifier, or when the session has no message of the user to answer.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` with `400` when the server cannot schedule the answer, for example because it has no AI provider for the chat or because another answer is still pending.
    ///     - The same errors as ``assistantSessions()`` otherwise.
    ///
    func requestAssistantReply(inSession sessionId: Int) async throws -> Int {
        try requireCredentials()
        logger.debug("Requesting an answer in Assistant chat session \(sessionId)...")

        let request = try makeOCSRequest(for: "apps/assistant/chat/generate", method: .get, queryItems: [URLQueryItem(name: "sessionId", value: "\(sessionId)")])
        let data = try await assistantResponse(for: request)

        return try decodePayload(AssistantGenerationResponse.Scheduled.self, from: data, describing: "the task generating the answer").taskId
    }

    ///
    /// Report on an answer requested with ``requestAssistantReply(inSession:)``.
    ///
    /// This does not wait for the answer: a client polls it, for example once a second, until the answer is no longer pending.
    ///
    /// The server stores the actions which wait for a confirmation a moment after the message of the answer. An answer reported in between comes without them, or with the actions the user answered before. With Context Agent installed, ask ``assistantSessionState(_:)`` once more when the answer is there.
    ///
    /// - Parameters:
    ///     - taskId: The identifier ``requestAssistantReply(inSession:)`` returned.
    ///     - sessionId: The ``AssistantSession/id`` of the session.
    ///
    /// - Returns: Whether the answer is pending, is complete, waits for the user to confirm actions, or failed.
    ///
    /// - Throws:
    ///     - ``RainmakerError/notFound`` when the session or the task does not exist, or when the answer was complete more than ten minutes ago but its message does not exist, for example because the user deleted it on another device.
    ///     - The same errors as ``assistantSessions()`` otherwise.
    ///
    func assistantReply(forTask taskId: Int, inSession sessionId: Int) async throws -> AssistantReply {
        try requireCredentials()

        let queryItems = [URLQueryItem(name: "taskId", value: "\(taskId)"), URLQueryItem(name: "sessionId", value: "\(sessionId)")]
        let request = try makeOCSRequest(for: "apps/assistant/chat/check_generation", method: .get, queryItems: queryItems)
        let (data, urlResponse) = try await session.data(for: request)

        switch (urlResponse as? HTTPURLResponse)?.statusCode {
            case 417:
                let pending = try decodePayload(AssistantGenerationResponse.Pending.self, from: data, describing: "the state of the pending answer")

                // The task succeeded, but no message carries it: the server has not stored the message yet, or the message does not exist any more.
                // Only the time tells, and it has to be generous, because the server stores the message of a spoken answer after another task for the speech, and its clock can differ from the one of this device.
                if pending.taskStatus == 3, let end = try await task(taskId).end, end < Date(timeIntervalSinceNow: -600) {
                    throw RainmakerError.notFound
                }

                return .pending(slowPickup: pending.slowPickup ?? false)
            case 400:
                let failure = try? jsonDecoder.decode(AssistantGenerationResponse.Failure.self, from: data)
                logger.debug("The answer of task \(taskId) failed.")
                return .failed(userFacingMessage: failure?.userFacingErrorMessage)
            default:
                let data = try assistantResponse(answering: data, urlResponse)
                let message = try decodePayload(AssistantMessage.self, from: data, describing: "the answer")
                let actions = try decodePayload(AssistantGenerationResponse.SessionState.self, from: data, describing: "the actions of the answer").sessionAgencyPendingActions ?? []

                return actions.isEmpty ? .completed(message) : .needsConfirmation(message, actions: actions)
        }
    }

    ///
    /// Tell what a chat session of Nextcloud Assistant waits for: a running answer, or actions the user has to confirm.
    ///
    /// A client asks this when it opens a session, to go on with an answer which was requested before a restart or on another device, and right before it confirms actions, because ``answerAssistantActions(confirming:inSession:)`` applies to whatever waits at that moment.
    ///
    /// - Parameters:
    ///     - sessionId: The ``AssistantSession/id`` of the session.
    ///
    /// - Returns: The running answer and the waiting actions.
    ///
    /// - Throws:
    ///     - ``RainmakerError/notFound`` when the user has no session with this identifier.
    ///     - The same errors as ``assistantSessions()`` otherwise.
    ///
    func assistantSessionState(_ sessionId: Int) async throws -> AssistantSessionState {
        try requireCredentials()

        let request = try makeOCSRequest(for: "apps/assistant/chat/check_session", method: .get, queryItems: [URLQueryItem(name: "sessionId", value: "\(sessionId)")])
        let data = try await assistantResponse(for: request)
        let state = try decodePayload(AssistantGenerationResponse.SessionState.self, from: data, describing: "the state of the session")

        return AssistantSessionState(replyTaskId: state.messageTaskId, pendingActions: state.sessionAgencyPendingActions ?? [])
    }

    ///
    /// Confirm or reject all actions Context Agent waits for in a chat session of Nextcloud Assistant, and have it go on.
    ///
    /// Like Assistant's web interface, this adds an empty message of the user, which only marks the answer and which clients do not show, and then asks for the next answer with the confirmation. Context Agent then performs or drops the actions and answers, which can be another ``AssistantReply/needsConfirmation(_:actions:)``.
    ///
    /// Sending an ordinary message instead and asking for its answer with ``requestAssistantReply(inSession:)`` rejects the actions as well.
    ///
    /// - Parameters:
    ///     - confirming: Whether to perform the actions.
    ///     - sessionId: The ``AssistantSession/id`` of the session.
    ///
    /// - Returns: The identifier of the task generating the next answer, which ``assistantReply(forTask:inSession:)`` reports on.
    ///
    /// - Throws:
    ///     - ``RainmakerError/unexpectedStatus(code:)`` with `400` when the actions are to be confirmed but none wait in the session. A rejection, and a confirmation with Assistant older than 4.3.0, starts a new answer in that case.
    ///     - The same errors as ``requestAssistantReply(inSession:)`` otherwise.
    ///
    func answerAssistantActions(confirming: Bool, inSession sessionId: Int) async throws -> Int {
        try requireCredentials()
        logger.debug("\(confirming ? "Confirming" : "Rejecting") the pending actions of Assistant chat session \(sessionId)...")

        _ = try await sendAssistantMessage("", toSession: sessionId)

        let queryItems = [URLQueryItem(name: "sessionId", value: "\(sessionId)"), URLQueryItem(name: "agencyConfirm", value: confirming ? "1" : "0")]
        let request = try makeOCSRequest(for: "apps/assistant/chat/generate", method: .get, queryItems: queryItems)
        let data = try await assistantResponse(for: request)

        return try decodePayload(AssistantGenerationResponse.Scheduled.self, from: data, describing: "the task generating the answer").taskId
    }

    ///
    /// Send a request to Assistant's chat API and return the body of a successful answer.
    ///
    /// The chat endpoints live below the OCS root but answer with plain JSON instead of the OCS envelope, with the HTTP status as the outcome and `{"error": …}` as the body of a failure. A `404` which carries the OCS envelope instead comes from OCS itself, because no app serves the route, which is how a missing Assistant app is told apart from a missing session or message. A `412` does not come from Assistant either: the server answers it when an administrator limited the app to groups the account is not in.
    ///
    internal func assistantResponse(for request: URLRequest) async throws -> Data {
        let (data, urlResponse) = try await session.data(for: request)

        return try assistantResponse(answering: data, urlResponse)
    }

    ///
    /// Check an answer already received from Assistant's chat API the way ``assistantResponse(for:)`` does, returning its body when it is a success.
    ///
    internal func assistantResponse(answering data: Data, _ urlResponse: URLResponse) throws -> Data {
        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        if (200 ... 299).contains(response.statusCode) {
            return data
        }

        if response.statusCode == 404 {
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]

            if object?["ocs"] != nil {
                throw RainmakerError.appUnavailable(app: "assistant")
            }

            throw RainmakerError.notFound
        }

        if response.statusCode == 412 {
            throw RainmakerError.appUnavailable(app: "assistant")
        }

        throw RainmakerError.unexpectedStatus(code: response.statusCode)
    }
}
