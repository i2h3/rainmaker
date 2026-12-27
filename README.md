<div align="center">
    <img src="Rainmaker.png" alt="Logo of Rainmaker" width="256" height="256" />
</div>

# Rainmaker

[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fi2h3%2Frainmaker%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/i2h3/rainmaker)
[![](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fi2h3%2Frainmaker%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/i2h3/rainmaker)
[![Tests](https://github.com/i2h3/rainmaker/actions/workflows/test.yml/badge.svg)](https://github.com/i2h3/rainmaker/actions/workflows/test.yml)
[![REUSE](https://api.reuse.software/badge/github.com/i2h3/rainmaker)](https://api.reuse.software/info/github.com/i2h3/rainmaker)

A simple Swift library and CLI to access [Nextcloud](https://www.nextcloud.com) programmatically: files, notifications, activities, notes (including incremental and chunked synchronization, summaries without their text, conflict detection, attachments, and helpers which predict a note's title and category and reference attachments from its content the way the notes and Text apps do), collectives, Talk conversations (listing them with their last message, reading their latest messages, starting one-to-one conversations with users found by a search, and sending messages and files into them), Nextcloud Assistant's chat (sessions, messages including voice messages, and awaiting answers), the server's AI task processing and the current user.
The library keeps no state between calls and needs no synchronization engine, so it suits a single action such as one of Shortcuts as well as a client keeping its own copy of an account's data.
For further information, see [the documentation which is built from the source code and deployed to GitHub pages](https://i2h3.github.io/rainmaker/). 

## Requirements

- Swift 6.2.3 or newer.
- iOS 15, macOS 12, tvOS 15, visionOS 1 or watchOS 8 or newer.
- A Nextcloud server. Every release is verified against the versions listed in `ServerVersion` in `Sources/RainmakerTestServerTags/`, currently Nextcloud 31, 32, 33, 34 and 35.
- For the notes features, the notes app serving its API in version 1.4 or newer, which it does since release 4.12.3. Deleting attachments and keeping them in a folder per note require release 6.1.0 or newer.
- For sending files into a Talk conversation, Talk 24 or newer with its folders per conversation enabled, which `Talk.storesAttachmentsPerConversation` tells.
- For the Assistant features, the Assistant app, which the `Assistant` capability tells, and AI providers for the task types its features are built on, which `Server.taskTypes()` lists. They are verified against Nextcloud 35 with Assistant 4.3.0.

## Transferring Files

`Server.download(_:to:force:)` and `Server.upload(_:to:force:chunkSize:)`, which the commands `download` and `upload` of `rainmaker-cli` call, copy a file or the content of a folder into a destination folder:

- Without `force`, nothing is overwritten or deleted. A file which already exists and a folder which is not empty are refused.
- With `force`, **everything in the destination which the source does not contain is deleted** when a folder is transferred, and a file which changed is overwritten, unless the one in the destination is newer. This is why the commands demand a `--destination` along with `--force`.
- A forced upload overwrites a file on the server only in the version which is there when the upload of that file begins. When somebody else changes, deletes or adds the file after that, it stays as they left it and the upload ends with an error. Another upload compares both versions anew: it keeps the one on the server without an error when it is newer, and overwrites it otherwise.
- A single file never takes the place of a folder of the same name, also with `force`.
- A symbolic link stands for what it leads to. An upload of a folder leaves out links to other folders and to nothing, and keeps what the server has in their place. A download follows links in the destination and deletes nothing behind them. A destination which is a link itself stands for the folder it leads to, so with `force`, everything else in there is deleted.
- A folder with names the local volume takes for the same one, such as `Photo.jpg` and `photo.jpg` on most Macs, is not downloaded.
- An upload sends only regular files. A pipe, a socket or a device is refused as the source and left out of a folder, and a file which cannot be read ends the upload before the server's version of it changes.
- An upload which ends with a timeout, a lost connection, a cancellation or an unexpected status can leave open what the server holds, because it may still finish the upload: the new file, the old one or one which is cut off. Only the size and the date of the uploaded file prove that it has arrived. The old ones, or no file at all, prove nothing, because the server updates them last. Give it as long as the upload itself does, which is up to 30 minutes, and then upload the file again. When the size is neither the old one nor the new one by then, delete the file on the server first, unless somebody else has changed it, because even a forced upload skips it. The error does not name the file, so compare all files after the upload of a folder. `rainmaker-cli list --recursive true --output-format json` shows their sizes and dates, the latter in seconds since 1 January 2001 UTC.
- A file dated before 2 January 1970 gets the upload time on the server, whose copy counts as newer from then on. A changed version which keeps such a date, as every file of a Nix store does, is therefore not uploaded any more, also with `force` and without an error.

## Testing

The test suite uses static fixtures committed under `Tests/RainmakerTests/Responses/` and isolated request doubles, so `swift test` needs no server and runs on every platform.

Most of these fixtures are generated automatically by the `record-fixtures` subcommand of `rainmaker-cli` (macOS with Docker only, never run in CI). It deploys ephemeral Nextcloud containers via [NextcloudContainerManager](https://github.com/i2h3/nextcloud-container-manager), installs the apps whose fixtures depend on them from the Nextcloud app store, records the test suite against them, and verifies the captures replay without a server:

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

[SwiftFormat](https://github.com/nicklockwood/SwiftFormat) was introduced into this project.
Before submitting a pull request, please ensure that your code changes comply with the currently configured code style.
You can run the following command in the root of the package repository clone:

```bash
swift package plugin --allow-writing-to-package-directory swiftformat --verbose --cache ignore
```

Also, there is a GitHub action run automatically which lints code changes in pull requests.
