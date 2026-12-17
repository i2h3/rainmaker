// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

public extension Server {
    ///
    /// List the chat sessions of Nextcloud Assistant the authenticated user has, which Assistant's web interface shows in its sidebar.
    ///
    /// Nextcloud Assistant is not part of a Nextcloud installation and has to be installed separately, which the ``Assistant`` capability tells in advance. Sessions created for assignments, which Assistant runs on a schedule, are not included.
    ///
    /// - Returns: The sessions in the order the server returns them.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/appUnavailable(app:)`` when the Assistant app is not available on the server.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server answers with something other than a list of sessions.
    ///     - Any other error that might occur during retrieval.
    ///
    func assistantSessions() async throws -> [AssistantSession] {
        try requireCredentials()
        logger.debug("Fetching the Assistant chat sessions...")

        let request = try makeOCSRequest(for: "apps/assistant/chat/sessions", method: .get, queryItems: [URLQueryItem(name: "isAssignment", value: "false")])
        let data = try await assistantResponse(for: request)

        return try decodeAssistantPayload([AssistantSession].self, from: data, describing: "a list of chat sessions")
    }

    ///
    /// Create a chat session of Nextcloud Assistant for the authenticated user.
    ///
    /// The title does not stay as given: see the warning on ``AssistantSession``.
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

        return try decodeAssistantPayload(AssistantSessionResponse.self, from: data, describing: "the created chat session").session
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
    /// Send a request to Assistant's chat API and return the body of a successful answer.
    ///
    /// The chat endpoints live below the OCS root but answer with plain JSON instead of the OCS envelope, with the HTTP status as the outcome and `{"error": …}` as the body of a failure. A `404` which carries the OCS envelope instead comes from OCS itself, because no app serves the route, which is how a missing Assistant app is told apart from a missing session or message.
    ///
    internal func assistantResponse(for request: URLRequest) async throws -> Data {
        let (data, urlResponse) = try await session.data(for: request)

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

        throw RainmakerError.unexpectedStatus(code: response.statusCode)
    }

    ///
    /// Decode the plain JSON body of an answer from Assistant's chat API, describing what was expected in the error thrown when it does not decode.
    ///
    internal func decodeAssistantPayload<Payload: Decodable>(_: Payload.Type, from data: Data, describing expectation: String) throws -> Payload {
        do {
            return try jsonDecoder.decode(Payload.self, from: data)
        } catch {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not answer with \(expectation): \(error)")
        }
    }
}
