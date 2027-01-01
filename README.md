<div align="center">
    <img src="Rainmaker.png" alt="Logo of Rainmaker" width="256" height="256" />
</div>

# Rainmaker

[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fi2h3%2Frainmaker%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/i2h3/rainmaker)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fi2h3%2Frainmaker%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/i2h3/rainmaker)
[![Tests](https://github.com/i2h3/rainmaker/actions/workflows/test.yml/badge.svg)](https://github.com/i2h3/rainmaker/actions/workflows/test.yml)
[![REUSE](https://api.reuse.software/badge/github.com/i2h3/rainmaker)](https://api.reuse.software/info/github.com/i2h3/rainmaker)

A simple Swift library and command line tool to access [Nextcloud](https://www.nextcloud.com) programmatically:

- **Files**, including the trash bin and the server's rules for names.
- **Accounts**: logging in through a browser or a QR code, app passwords, wiping a device, the current user, other users and their avatars.
- **Server**: its status, capabilities and apps, and a stream of changes.
- **Unified search** through files, Talk, notes, calendars and whatever else the apps of the server offer.
- **Activities**, **notifications** and **collectives**.
- **Notes**: incremental and chunked synchronization, summaries without their text, conflict detection, attachments, and helpers which predict a note's title and category and reference its attachments the way the notes and Text apps do.
- **Talk**: conversations with their last message, the latest messages of one, one-to-one conversations with users found by a search, and sending messages and files.
- **Nextcloud Assistant**: chat sessions, text and voice messages, and requesting answers.
- **AI tasks** of the server's task processing.

The tool `rainmaker-cli` covers most of this, but not the unified search, Nextcloud Assistant and AI tasks, for example.

The library keeps no state between calls and needs no synchronization engine, so it suits a single action in Shortcuts as well as an app which keeps its own copy of an account's data.
For further information, see [the documentation which is built from the source code and deployed to GitHub Pages](https://i2h3.github.io/rainmaker/).

## Requirements

- Swift 6.2.3 or newer.
- iOS 15, macOS 12, tvOS 15, visionOS 1 or watchOS 8, or newer.
- A Nextcloud server. Every release of Rainmaker is verified against Nextcloud 31, 32, 33, 34 and 35, the versions listed in `ServerVersion` in `Sources/RainmakerTestServerTags/`.
- For logging in through a QR code which holds a one-time token, Nextcloud 33 or newer.
- For the notes features, the notes app 4.12.3 or newer, which serves version 1.4 of its API. Deleting attachments and keeping them in a folder per note require release 6.1.0 or newer.
- For sending files into a Talk conversation, Talk 24 or newer with its folders per conversation enabled, which `Talk.storesAttachmentsPerConversation` tells.
- For the Assistant features, Nextcloud 35 or newer with the Assistant app 4.0.0 or newer, or 4.3.0 or newer for searching messages, which the `Assistant` capability tells, and AI providers for the task types its features are built on, which `Server.taskTypes()` lists. They are verified against Nextcloud 35 with Assistant 4.3.0.

## Getting Started

Add the package to your Xcode project or package manifest, and its product `Rainmaker` to your target:

```swift
.package(url: "https://github.com/i2h3/rainmaker", from: "6.0.0")
```

Create a `Server` with an app password rather than the password of the account, and call its methods:

```swift
import Foundation
import Rainmaker

let server = Server(address: URL(string: "https://cloud.example.com")!, password: "app password", user: "alice")
let items: [Item] = try await server.enumerate(at: "/", recursively: false)
print(items.map(\.path))
```

The tool runs from a clone of this repository and describes its commands and options itself:

```bash
swift run rainmaker-cli --help
```

## Transferring Files

`Server.download(_:to:force:)` and `Server.upload(_:to:force:chunkSize:)`, which the commands `download` and `upload` of `rainmaker-cli` call, copy a file or the content of a folder into a destination folder:

- The destination folder has to exist for a single file. For a folder, it is created when it is missing, on the server only when its parent exists.
- Without `force`, nothing is overwritten or deleted. A file which already exists and a folder which is not empty are refused.
- With `force`, **everything in the destination which the source does not contain is deleted** when a folder is transferred, and a file which changed is overwritten, unless the one in the destination is newer. This is why the commands demand a `--destination` along with `--force`.
- When somebody else changes, deletes or adds a file on the server while it is being uploaded with `force`, it stays as they left it and the upload ends with an error. Another upload keeps their version without an error when it is newer, and overwrites it otherwise.
- A single file never takes the place of a folder of the same name, not even with `force`.
- A symbolic link stands for what it leads to. An upload of a folder leaves out broken links and links to other folders, and keeps what the server has in their place. A download follows links in the destination and deletes nothing behind them. A destination which is a link itself stands for the folder it leads to, so with `force`, everything else in there is deleted.
- A folder which holds names the local volume treats as the same, such as `Photo.jpg` and `photo.jpg` on most Macs, is not downloaded.
- An upload sends only regular files. A pipe, a socket or a device is refused as the source and left out of a folder, and a file which cannot be read ends the upload before the server's version of it changes.
- A file dated before 2 January 1970 gets the upload time on the server, whose copy counts as newer from then on. A changed version which keeps such a date, as every file of a Nix store does, is therefore not uploaded, not even with `force`, and no error says so.

An upload which ends with a timeout, a lost connection, a cancellation or an unexpected status can leave open what the server holds: the new file, the old one or one which is cut off. The server may still finish the upload:

- Only the size and the date of the uploaded file prove that it has arrived. The server updates them last, so the old ones, or no file at all, prove nothing.
- Give the server as long as the upload itself does, which is up to 30 minutes, and then upload the file again.
- When the date is newer than that of the uploaded file by then, and the size is another one, delete the file on the server first, unless somebody else has changed it, because even a forced upload skips it.
- The error does not name the file, so compare all files after the upload of a folder. `rainmaker-cli list --recursive true --output-format json` shows their sizes and dates, the latter in seconds since 1 January 2001 UTC.

## Testing

The test suite uses static fixtures committed under `Tests/RainmakerTests/Responses/` and isolated request doubles, so `swift test` needs no server.
The tests of the library also run in the simulators of the other platforms, through `xcodebuild` and the scheme `Rainmaker-Package`.

Most of these fixtures are generated by the `record-fixtures` subcommand of `rainmaker-cli` (macOS with Docker only, never run in CI). It deploys ephemeral Nextcloud containers via [NextcloudContainerManager](https://github.com/i2h3/nextcloud-container-manager), installs the apps the fixtures depend on from the Nextcloud app store and GitHub, records the test suite against the containers, and verifies that the captures replay without a server:

```bash
# Regenerate fixtures for all supported versions, then review and commit the diff.
swift run rainmaker-cli record-fixtures
git diff Tests/RainmakerTests/Responses
```

Scope a run with `--version <tag>` and `--filter <substring>`.
A few suites keep hand-authored fixtures instead, because a plain container cannot reproduce the responses they need; `recordableSuites` in `Sources/RainmakerCLI/Fixtures/FixtureOrchestrator.swift` lists which suites record and why the others do not.
See [AGENTS.md](AGENTS.md) for details.

## License

See [LICENSE](LICENSE).

## Contributing

The code is formatted with [SwiftFormat](https://github.com/nicklockwood/SwiftFormat).
Before submitting a pull request, run this command in the root of your clone:

```bash
swift package plugin --allow-writing-to-package-directory swiftformat --verbose --cache ignore
```

A GitHub action checks the format in every pull request which changes Swift code.
