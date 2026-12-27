// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import ArgumentParser
import Foundation
import Rainmaker

///
/// Local content upload command.
///
/// This is the counterpart of ``Download``.
///
struct Upload: AsyncParsableCommand {
    ///
    /// The configuration which describes this command to the argument parser.
    ///
    static let configuration = CommandConfiguration(abstract: "Upload a file or directory to a folder on the server.")

    ///
    /// The credentials shared across commands which require authentication.
    ///
    @OptionGroup
    var authenticatedArguments: AuthenticatedArguments

    ///
    /// The connection arguments shared across commands which do not require authentication.
    ///
    @OptionGroup
    var unauthenticatedArguments: UnauthenticatedArguments

    ///
    /// The local file or directory to upload.
    ///
    @Option(help: "Local file or directory to upload.")
    var source: String

    ///
    /// The remote directory to upload the source into, or `nil` for the root folder of the account.
    ///
    @Option(help: "Remote folder to put the file or the content of the directory into. For a single file it has to exist, for a directory only its parent. Defaults to the root folder of the account, but has to be given with --force.")
    var destination: String?

    ///
    /// Whether the remote state should be replaced with the local one, which requires a ``destination``.
    ///
    @Flag(help: "Whether to replace the remote state with the local one. Overwrites remote files which changed, unless they are newer. When a folder is uploaded, everything else in the destination is deleted.")
    var force: Bool = false

    ///
    /// The size in bytes of the chunks a file larger than this is uploaded in.
    ///
    @Option(help: "Size in bytes of the chunks a file larger than this is uploaded in. Raised to 5 MiB when smaller.")
    var chunkSize: Int = Server.defaultChunkSize

    ///
    /// Refuses a forced upload without a destination, because the content of the whole account would be deleted in favor of the source.
    ///
    /// An empty path is what an unset variable of a script leaves. As a destination it counts as none, and as a source it would stand for the current directory.
    ///
    func validate() throws {
        if source.isEmpty {
            throw ValidationError("--source must not be empty. The current directory is \".\".")
        }

        if force, destination?.isEmpty != false {
            throw ValidationError("--force requires --destination, because everything else in the destination is deleted when a folder is uploaded.")
        }
    }

    ///
    /// Runs the command.
    ///
    func run() async throws {
        guard let address = URL(string: unauthenticatedArguments.hostValue) else {
            throw RainmakerCommandError.invalidAddress
        }

        let server = Server(address: address, password: authenticatedArguments.passwordValue, user: authenticatedArguments.userValue)

        do {
            try await server.upload(URL(localArgument: source), to: destination ?? "/", force: force, chunkSize: chunkSize)
        } catch let error as CocoaError {
            guard let path = error.filePath else {
                throw error
            }

            // The text of the system holds only the last component of the path, which many files of a folder may share.
            throw CocoaError(error.code, userInfo: [NSLocalizedDescriptionKey: "\(error.localizedDescription) (\(path))"])
        }
    }
}
