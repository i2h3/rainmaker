// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// Where a ``ProcessingTask`` stands.
///
/// The enum is marked as nonexhaustive, so a later minor version can add cases, and a switch in another package needs `@unknown default`.
///
@nonexhaustive
public enum ProcessingTaskStatus: String, Codable, Hashable, Sendable {
    ///
    /// The task waits for a worker to pick it up, which on a server without a dedicated background job worker can take minutes.
    ///
    case scheduled = "STATUS_SCHEDULED"

    ///
    /// A provider is working on the task.
    ///
    case running = "STATUS_RUNNING"

    ///
    /// The task ended with an output.
    ///
    case successful = "STATUS_SUCCESSFUL"

    ///
    /// The task ended without an output.
    ///
    case failed = "STATUS_FAILED"

    ///
    /// The task was cancelled before it ended.
    ///
    case cancelled = "STATUS_CANCELLED"

    ///
    /// The server does not know, or reports a status this library does not know.
    ///
    case unknown = "STATUS_UNKNOWN"

    ///
    /// Whether the task has ended and will not change any more.
    ///
    public var hasEnded: Bool {
        self == .successful || self == .failed || self == .cancelled
    }

    ///
    /// Decode a status, reading any status this library does not know as ``unknown``.
    ///
    public init(from decoder: any Decoder) throws {
        self = try ProcessingTaskStatus(rawValue: decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }
}
