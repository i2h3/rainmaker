// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

public extension Server {
    ///
    /// List the kinds of AI tasks the server can run for the authenticated user.
    ///
    /// Task processing is part of every Nextcloud installation, but a task type is only listed while some provider is registered for it, which takes an app connecting the server to an AI backend, such as the OpenAI and LocalAI integration.
    ///
    /// > Warning: A listed task type does not prove that a task of that type can complete. A provider can itself depend on task types for which no provider exists: Nextcloud Assistant registers providers for ``TaskType/audioToAudioChat`` that run ``TaskType/audioToText``, ``TaskType/textToTextChat`` and ``TaskType/textToSpeech`` one after another, so a server without any AI backend still lists it. Check the task types a feature is built from rather than only the one it is scheduled as.
    ///
    /// The names and descriptions are translated into the account's language.
    ///
    /// - Returns: The task types, ordered by identifier.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any non-success response.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when the server answers with something other than a list of task types.
    ///     - Any other error that might occur during retrieval.
    ///
    func taskTypes() async throws -> [TaskType] {
        try requireCredentials()
        logger.debug("Fetching the task types...")

        let request = try makeOCSRequest(for: "taskprocessing/tasktypes", method: .get)
        let (data, urlResponse) = try await session.data(for: request)
        try validateTaskProcessingResponse(urlResponse)

        let envelope: TaskTypesResponse

        do {
            envelope = try jsonDecoder.decode(TaskTypesResponse.self, from: data)
        } catch {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not answer with a list of task types: \(error)")
        }

        return envelope.ocs.data.types.map { id, entry in
            TaskType(id: id, name: entry.name, description: entry.description, inputShape: entry.inputShape ?? [:], optionalInputShape: entry.optionalInputShape ?? [:], outputShape: entry.outputShape ?? [:], optionalOutputShape: entry.optionalOutputShape ?? [:], isInternal: entry.isInternal ?? false)
        }
        .sorted { $0.id < $1.id }
    }

    ///
    /// Check the status of a response from the task processing API, which answers within the OCS envelope with the HTTP status as the outcome.
    ///
    private func validateTaskProcessingResponse(_ urlResponse: URLResponse) throws {
        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        guard (200 ... 299).contains(response.statusCode) else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }
    }
}
