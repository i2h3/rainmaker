// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import ArgumentParser
import Foundation
import Rainmaker

///
/// Remote content download command.
///
struct Download: AsyncParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Download a file or directory from the server.")

    @OptionGroup
    var authenticatedArguments: AuthenticatedArguments

    @OptionGroup
    var unauthenticatedArguments: UnauthenticatedArguments

    @Option(help: "Remote path to download.")
    var source: String

    ///
    /// The local directory to download the source into, or `nil` for the current one.
    ///
    @Option(help: "Local directory to put the file or the content of the directory into. It has to exist for a single file. Defaults to the current directory, but has to be given with --force.")
    var destination: String?

    ///
    /// Whether the local state should be replaced with the remote one, which requires a ``destination``.
    ///
    @Flag(help: "Whether to replace the local state with the remote one. Overwrites local files which changed, unless they are newer. When a folder is downloaded, everything else in the destination is deleted.")
    var force: Bool = false

    ///
    /// Refuses a forced download without a destination, because everything in the current directory, such as the home folder, would be deleted in favor of the source.
    ///
    /// An empty path is what an unset variable of a script leaves. As a destination it counts as none, and as a source it would stand for the whole account.
    ///
    func validate() throws {
        if source.isEmpty {
            throw ValidationError("--source must not be empty. The root folder of the account is \"/\".")
        }

        if force, destination?.isEmpty != false {
            throw ValidationError("--force requires --destination, because everything else in the destination is deleted when a folder is downloaded.")
        }
    }

    func run() async throws {
        guard let address = URL(string: unauthenticatedArguments.hostValue) else {
            throw RainmakerCommandError.invalidAddress
        }

        let server = Server(address: address, password: authenticatedArguments.passwordValue, user: authenticatedArguments.userValue)

        try await server.download(source, to: URL(localArgument: destination ?? "."), force: force)
    }
}
