// SPDX-FileCopyrightText: 2025 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// The features of `URLSession` a ``Server`` sends its requests through, defined as a protocol so that something else can take its place, such as a double in tests.
///
/// Every answer has to be an `HTTPURLResponse`, because the calls of ``Server`` fail with ``RainmakerError/responseDecodingFailed(reason:)`` otherwise.
/// The file ``download(for:delegate:)`` returns belongs to ``Server``, which moves or deletes it, so return a copy of a file which is needed again, such as a fixture.
///
public protocol Requesting: Sendable {
    ///
    /// Send a request and return the body of the answer, as `URLSession.data(for:)` does.
    ///
    func data(for request: URLRequest) async throws -> (Data, URLResponse)

    ///
    /// Send a request and return a temporary file with the body of the answer, as `URLSession.download(for:delegate:)` does.
    ///
    func download(for request: URLRequest, delegate: (any URLSessionTaskDelegate)?) async throws -> (URL, URLResponse)

    ///
    /// Send a request with the content of a local file as its body and return the body of the answer, as `URLSession.upload(for:fromFile:delegate:)` does.
    ///
    func upload(for request: URLRequest, fromFile fileURL: URL, delegate: (any URLSessionTaskDelegate)?) async throws -> (Data, URLResponse)
}
