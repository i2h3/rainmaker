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
    @Option(help: "Local directory to download to. Defaults to the current directory, but has to be given with --force.")
    var destination: String?

    ///
    /// Whether the local state should be replaced with the remote one, which requires a ``destination``.
    ///
    @Flag(help: "Whether to replace the local state with the remote one. Overwrites local files which changed, unless they are newer. When a folder is downloaded, everything else in the destination is deleted.")
    var force: Bool = false

    ///
    /// Refuses a forced download without a destination, because everything in the current directory, such as the home folder, would be deleted in favor of the source.
    ///
    func validate() throws {
        if force, destination == nil {
            throw ValidationError("--force requires --destination, because everything else in the destination is deleted when a folder is downloaded.")
        }
    }

    func run() async throws {
        guard let address = URL(string: unauthenticatedArguments.hostValue) else {
            throw RainmakerCommandError.invalidAddress
        }

        let server = Server(address: address, password: authenticatedArguments.passwordValue, user: authenticatedArguments.userValue)
        // `URL(fileURLWithPath:)` does not expand `~`; do it ourselves so paths like `~/Downloads/Rainmaker`
        // resolve to the user's home directory instead of a literal `~` folder.
        let expandedDestination = ((destination ?? ".") as NSString).expandingTildeInPath
        let destinationURL = URL(fileURLWithPath: expandedDestination, isDirectory: true)

        try await server.download(source, to: destinationURL, force: force)
    }
}
