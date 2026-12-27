// SPDX-FileCopyrightText: 2025 Iva Horn
// SPDX-License-Identifier: MIT

import ArgumentParser
import Foundation

///
/// Main command of this application.
///
@main
struct Rainmaker: AsyncParsableCommand {
    static let configuration: CommandConfiguration = {
        var subcommands: [any ParsableCommand.Type] = [Activities.self, ActivityFilters.self, Capabilities.self, Collectives.self, Conversations.self, CreateDirectory.self, CurrentUser.self, Delete.self, DeleteAppPassword.self, Download.self, Info.self, List.self, Login.self, Move.self, Navigation.self, Notes.self, NotesSettings.self, Notifications.self, Poll.self, SearchUsers.self, Trash.self, Upload.self, Watch.self]

        // The fixture recorder controls Docker and is therefore available on macOS only.
        #if os(macOS)
            subcommands.append(RecordFixtures.self)
        #endif

        return CommandConfiguration(commandName: "rainmaker-cli", subcommands: subcommands, helpNames: .long)
    }()
}
