// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// The server's Nextcloud Assistant capability, advertised when the Assistant app is installed.
///
/// Nextcloud Assistant is not part of a Nextcloud installation and has to be installed separately. When it is, the server advertises this object under the `assistant` key, which is what a client checks before it uses Assistant's chat: `try await capabilities().get(Assistant.self)?.isAppVersion(atLeast: "4.3.0") == true`. An account which may not use the app sees this object as well, see ``isEnabled``.
///
/// The app answering does not mean that Assistant can answer anything: that takes AI providers for the task types its features are built on, which only ``Server/taskTypes()`` tells.
///
public struct Assistant: Capability {
    ///
    /// The name of the object the server advertises this capability under.
    ///
    public static let key = "assistant"

    ///
    /// The release of the Assistant app, such as `"4.3.0"`, or `nil` when the server omits it.
    ///
    public let version: String?

    ///
    /// Whether the account may use the app and Assistant's button is shown to it on the web, which is `false` when the server omits the flag.
    ///
    /// A value of `false` does not mean that the chat is unavailable, because it has two causes which cannot be told apart. The user or an administrator can have hidden the button, and the chat works nevertheless. Or the account may not use the app, and every request of the chat fails with ``RainmakerError/appUnavailable(app:)``. A call such as ``Server/assistantSessions()`` tells.
    ///
    public let isEnabled: Bool

    ///
    /// The keys of the capability object, mapping ``isEnabled`` to the server's `enabled`.
    ///
    private enum CodingKeys: String, CodingKey {
        case version
        case isEnabled = "enabled"
    }

    ///
    /// Create a capability value, for example to stand in for a server in tests.
    ///
    public init(version: String? = nil, isEnabled: Bool = false) {
        self.version = version
        self.isEnabled = isEnabled
    }

    ///
    /// Decode the capability object, treating a missing ``isEnabled`` as `false`.
    ///
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(String.self, forKey: .version)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
    }

    ///
    /// Whether the Assistant app is at least the release `minimum`, compared numerically the way ``Notes/isAppVersion(atLeast:)`` compares releases of the notes app, and `false` when ``version`` is missing or not made of numbers.
    ///
    public func isAppVersion(atLeast minimum: String) -> Bool {
        guard let version else {
            return false
        }

        guard let result = Notes.compareAppVersions(version, minimum) else {
            return false
        }

        return result != .orderedAscending
    }
}
