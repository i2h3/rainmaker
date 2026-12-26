// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

public extension Server {
    ///
    /// Upload a local file for Nextcloud Assistant, such as the recording of a voice message, and return the identifier to attach it to a message with.
    ///
    /// The file lands in the folder `Assistant` of the user's files, below a name the server prefixes with the date and time, and stays there: neither Assistant nor deleting the session removes it. It counts towards the user's quota.
    ///
    /// The body is staged in a temporary file which is sent through an upload task and removed when the call ends.
    ///
    /// - Parameters:
    ///     - source: The local file to upload.
    ///     - fileName: The name to store the file under, whose extension tells the server what kind of file it is, or `nil` for the name of `source`.
    ///
    /// - Returns: The uploaded file.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/appUnavailable(app:)`` when the Assistant app is not available on the server or when the account may not use it.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response, such as `400` when the server could not store the file.
    ///     - ``RainmakerError/responseDecodingFailed(reason:)`` when a success response does not describe the stored file.
    ///     - `CancellationError` when the calling task is cancelled while the body is staged.
    ///     - Any other error that might occur while staging or sending the file.
    ///
    func uploadAssistantFile(_ source: URL, fileName: String? = nil) async throws -> AssistantUpload {
        try requireCredentials()
        logger.debug("Uploading a file for Assistant...")

        let name = fileName ?? source.lastPathComponent
        let form = MultipartFormData()
        let body = makeMultipartStagingLocation()

        defer {
            try? fileManager.removeItem(at: body)
        }

        try form.writeFile(from: source, fieldName: "data", fileName: name, to: body, bufferSize: Self.stagingBufferSize)
        try Task.checkCancellation()

        return try await uploadAssistantFile(stagedAt: body, as: form, named: name)
    }

    ///
    /// Upload bytes already in memory for Nextcloud Assistant, such as a recording, and return the identifier to attach them to a message with.
    ///
    /// This is the counterpart of ``uploadAssistantFile(_:fileName:)-(URL,String?)`` for bytes in memory, which is why the name to store them under is required. Everything about where the file ends up and how the call fails is the same as there.
    ///
    /// - Parameters:
    ///     - data: The bytes to upload.
    ///     - fileName: The name to store the bytes under, whose extension tells the server what kind of file it is.
    ///
    /// - Returns: The uploaded file.
    ///
    /// - Throws: The same errors as ``uploadAssistantFile(_:fileName:)-(URL,String?)``.
    ///
    func uploadAssistantFile(_ data: Data, fileName: String) async throws -> AssistantUpload {
        try requireCredentials()
        logger.debug("Uploading a file for Assistant...")

        let form = MultipartFormData()
        let body = makeMultipartStagingLocation()

        defer {
            try? fileManager.removeItem(at: body)
        }

        try form.write(data, fieldName: "data", fileName: fileName, to: body)

        return try await uploadAssistantFile(stagedAt: body, as: form, named: fileName)
    }

    ///
    /// Download a file attached to a message of a chat session of Nextcloud Assistant, such as the recording of a voice message or a spoken answer.
    ///
    /// Which endpoint serves the file depends on who wrote the message: a file the user attached is one of the user's files, while a file Assistant produced is the output of a task, which is the attachment's own ``AssistantAttachment/taskId`` when it has one and the message's ``AssistantMessage/taskId`` otherwise.
    ///
    /// - Parameters:
    ///     - attachment: The attachment to download.
    ///     - message: The message the attachment belongs to.
    ///     - destination: The local location to write the file to.
    ///     - force: Whether to replace a file already at `destination`.
    ///
    /// - Returns: The downloaded file with the media type the server announced for it.
    ///
    /// - Throws:
    ///     - ``RainmakerError/credentialsRequired`` when no credentials are set.
    ///     - ``RainmakerError/notFound`` when the file is gone or not the user's, or when an attachment of Assistant has no task to download it through.
    ///     - ``RainmakerError/fileAlreadyExists(_:)`` when a file is at `destination` and `force` is `false`.
    ///     - ``RainmakerError/appUnavailable(app:)`` when the account may not use the Assistant app.
    ///     - ``RainmakerError/unexpectedStatus(code:)`` for any other non-success response.
    ///     - Any other error that might occur during the download or while moving the file into place.
    ///
    func downloadAssistantAttachment(_ attachment: AssistantAttachment, of message: AssistantMessage, to destination: URL, force: Bool = false) async throws -> AssistantFile {
        try requireCredentials()
        logger.debug("Downloading file \(attachment.fileId) of Assistant message \(message.id)...")

        let path: String

        if message.role == .human {
            path = "apps/assistant/api/v1/file/\(attachment.fileId)/display"
        } else {
            guard let taskId = attachment.taskId ?? message.taskId else {
                throw RainmakerError.notFound
            }

            path = "apps/assistant/api/v1/task/\(taskId)/output-file/\(attachment.fileId)/download"
        }

        do {
            let response = try await download(makeOCSRequest(for: path, method: .get), to: destination, force: force)

            return AssistantFile(location: destination, contentType: response.value(forHTTPHeaderField: "Content-Type") ?? "application/octet-stream")
        } catch RainmakerError.unexpectedStatus(code: 412) {
            throw RainmakerError.appUnavailable(app: "assistant")
        }
    }

    ///
    /// Send a staged multipart body to Assistant's upload endpoint, which both variants of ``uploadAssistantFile(_:fileName:)-(URL,String?)`` end in.
    ///
    /// The file goes into the form field `data`, and its name additionally into the query parameter `filename`, which the server takes as the name to store the file under.
    ///
    private func uploadAssistantFile(stagedAt body: URL, as form: MultipartFormData, named name: String) async throws -> AssistantUpload {
        var request = try makeOCSRequest(for: "apps/assistant/api/v1/input-file", method: .post, queryItems: [URLQueryItem(name: "filename", value: name)])
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")

        let (data, urlResponse) = try await session.upload(for: request, fromFile: body, delegate: nil)

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        if response.statusCode == 404 || response.statusCode == 412 {
            throw RainmakerError.appUnavailable(app: "assistant")
        }

        guard (200 ... 299).contains(response.statusCode) else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        do {
            return try jsonDecoder.decode(AssistantUploadResponse.self, from: data).ocs.data
        } catch {
            throw RainmakerError.responseDecodingFailed(reason: "The server did not answer with the uploaded file: \(error)")
        }
    }

    ///
    /// Download what `request` answers with to `destination`, as the downloads of Assistant attachments and task files share it, and return the response.
    ///
    /// The payload is staged next to its destination and moved into place only once complete, so a failed download never leaves a partial file at `destination`.
    ///
    internal func download(_ request: URLRequest, to destination: URL, force: Bool) async throws -> HTTPURLResponse {
        // Checked before the download so that a call which cannot succeed sends nothing. A directory is refused even when forced, because replacing it would delete everything in it.
        try fileManager.assertNotDirectory(at: destination)

        if force == false {
            try fileManager.assertFileDoesNotExist(at: destination)
        }

        let (location, urlResponse) = try await session.download(for: request, delegate: nil)

        defer {
            try? fileManager.removeItem(at: location)
        }

        guard let response = urlResponse as? HTTPURLResponse else {
            throw RainmakerError.responseDecodingFailed(reason: "Failed to cast URLResponse to HTTPURLResponse.")
        }

        if response.statusCode == 404 {
            throw RainmakerError.notFound
        }

        guard (200 ... 299).contains(response.statusCode) else {
            throw RainmakerError.unexpectedStatus(code: response.statusCode)
        }

        if force == false {
            try fileManager.assertFileDoesNotExist(at: destination)
        }

        let stagingLocation = destination.downloadStagingLocation()

        defer {
            try? fileManager.removeItem(at: stagingLocation)
        }

        try fileManager.moveItem(at: location, to: stagingLocation)
        try fileManager.assertNotDirectory(at: destination)

        if fileManager.fileExists(atPath: destination.compatibilityPath(percentEncoded: false)) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: stagingLocation)
        } else {
            try fileManager.moveItem(at: stagingLocation, to: destination)
        }

        return response
    }
}
