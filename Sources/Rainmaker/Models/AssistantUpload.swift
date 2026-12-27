// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A file uploaded for Nextcloud Assistant with ``Server/uploadAssistantFile(_:fileName:)-(URL,String?)``, ready to be attached to a message as an ``AssistantAttachment``.
///
/// The file lands in Assistant's folder in the user's files, by default `Assistant`, and stays there: neither Assistant nor deleting the session removes it.
///
public struct AssistantUpload: Model, Decodable, Hashable {
    ///
    /// The identifier of the file, which an ``AssistantAttachment`` takes.
    ///
    public let fileId: Int

    ///
    /// Where the server stored the file, such as `/admin/files/Assistant/2026-12-17_09.03.39 voice.m4a`.
    ///
    public let path: String

    ///
    /// The keys the server uses.
    ///
    private enum CodingKeys: String, CodingKey {
        case fileId
        case path = "filePath"
    }

    ///
    /// Create an upload value, for example to stand in for a server in tests.
    ///
    public init(fileId: Int, path: String) {
        self.fileId = fileId
        self.path = path
    }
}
