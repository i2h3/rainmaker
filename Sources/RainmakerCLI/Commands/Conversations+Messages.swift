// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import ArgumentParser
import Foundation
import Rainmaker

extension Conversations {
    ///
    /// Message listing subcommand, which calls ``Server/messages(ofConversation:limit:)``.
    ///
    /// The server sends the messages newest first, while a terminal reads top to bottom, so the plain output prints them oldest first.
    ///
    struct Messages: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Print the latest messages of a Talk conversation. Requires the server's Talk app.")

        @OptionGroup
        var authenticatedArguments: AuthenticatedArguments

        ///
        /// Whether to print the messages as plain text or as JSON.
        ///
        @OptionGroup
        var formatArguments: FormatArguments

        @OptionGroup
        var unauthenticatedArguments: UnauthenticatedArguments

        ///
        /// The token of the conversation to load the messages of.
        ///
        @Option(help: "The token of the conversation to load the messages of, as shown by `conversations list`.")
        var token: String

        ///
        /// How many of the latest messages to load.
        ///
        @Option(help: "How many of the latest messages to load. The server caps this at 200.")
        var limit: Int = 100

        func run() async throws {
            guard let address = URL(string: unauthenticatedArguments.hostValue) else {
                throw RainmakerCommandError.invalidAddress
            }

            let server = Server(address: address, password: authenticatedArguments.passwordValue, user: authenticatedArguments.userValue)
            let messages = try await server.messages(ofConversation: token, limit: limit)

            switch formatArguments.outputFormat {
                case .json:
                    let encoder = JSONEncoder()
                    encoder.dateEncodingStrategy = .iso8601
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]

                    let data = try encoder.encode(messages)

                    guard let json = String(data: data, encoding: .utf8) else {
                        throw RainmakerCommandError.encodingError
                    }

                    print(json)
                case .plain:
                    let formatter = ISO8601DateFormatter()

                    for message in messages.reversed() {
                        // A message can be multi-line Markdown, which would break the one line per message a terminal expects, so its line breaks become spaces.
                        print("\(formatter.string(from: message.timestamp))\t\(message.actorDisplayName)\t\(message.message.replacingOccurrences(of: "\n", with: " "))")
                    }
            }
        }
    }
}
