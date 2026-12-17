// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// A file attached to an ``AssistantMessage``, as ``Server/downloadAssistantAttachment(_:of:to:force:)`` downloaded it.
///
public struct AssistantFile: Model, Hashable {
    ///
    /// The local location the file was written to.
    ///
    public let location: URL

    ///
    /// The media type the server announced for the file, such as `audio/mpeg`, or `application/octet-stream` when it announced none.
    ///
    public let contentType: String

    ///
    /// Create a file value, for example to stand in for a server in tests.
    ///
    public init(location: URL, contentType: String) {
        self.location = location
        self.contentType = contentType
    }
}
