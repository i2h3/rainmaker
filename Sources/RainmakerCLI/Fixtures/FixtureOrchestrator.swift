// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

#if os(macOS)
    import Foundation
    import NextcloudContainerManager
    import Rainmaker
    import RainmakerTestServerTags

    ///
    /// Drives the end-to-end fixture recording: deploying a container per server version, provisioning it, recording each test against it, and finally verifying the captures replay without a server.
    ///
    struct FixtureOrchestrator {
        ///
        /// The server versions recorded when none are given explicitly.
        ///
        /// Derived from the shared ``ServerVersion`` so the list is never duplicated: a version listed there is recorded as well. The tool process leaves `RAINMAKER_FIXTURE_VERSION` unset, so every supported version is returned.
        ///
        static var defaultVersions: [String] {
            ServerVersion.allCases.map(\.rawValue)
        }

        ///
        /// The test suites whose tests issue live requests against the deployed container and therefore produce fixtures by recording.
        ///
        /// Excluded are suites that never touch the network (request-factory and fixture self-tests) and those whose fixtures are hand-authored with synthetic, version-independent values that a live server cannot reproduce: `TrashTests` (asserts fixed trash identifiers and deletion timestamps), `PollTests` (a successful poll needs a completed browser flow, and it targets the canonical address rather than the container), `NotificationsTests` (the queued notifications depend on server state a plain baseline does not produce), `ActivityTests` (the recorded activities depend on the same, and the end of the stream, the previews and an absent activity app cannot be provoked on a live container), `UserAvatarTests` (an account of a plain baseline has no uploaded picture to tell from the monogram the server draws) and `CollectivesTests` (the collectives app is not part of a Nextcloud installation, and installing it mounts a folder of its own into the account's files, which both changes the listings `ListingTests` records and makes the forced baseline reset of ``FixtureProvisioner/reset()`` treat that mount as an orphan to delete). Those are carried forward across versions instead.
        ///
        /// `ConversationsTests` and `ConversationMutationTests` record although the Talk app they need is not part of a Nextcloud installation either, because Talk keeps its conversations outside the account's files and mounts nothing into them, so neither `ListingTests` nor the baseline reset notices it. The file `ConversationMutationTests` sends on Talk 24 does land in the account's files, in a folder below `Talk` which the next baseline reset removes together with the share of that folder. See ``installedApps``.
        ///
        static let recordableSuites: Set<String> = [
            "AssistantTests",
            "CapabilitiesTests",
            "ConversationMutationTests",
            "ConversationsTests",
            "CreateDirectoryTests",
            "CurrentUserTests",
            "DeleteTests",
            "DownloadTests",
            "FileNameRejectionTests",
            "InfoTests",
            "ListingTests",
            "LoginTests",
            "MoveTests",
            "NavigationTests",
            "NoteAttachmentTests",
            "NoteMutationTests",
            "NotesTests",
            "SearchTests",
            "UploadTests",
            "UserIdTests",
        ]

        ///
        /// The identifier of the notes app, which `NotesTests`, `NoteMutationTests` and `NoteAttachmentTests` cannot record anything without.
        ///
        /// It is named on its own rather than only as part of ``installedApps`` because what follows its installation is a lookup specific to it, namely ``resolveNotesFolder(on:)``.
        ///
        static let notesApp = "notes"

        ///
        /// The identifier of the Talk app, which `ConversationsTests` and `ConversationMutationTests` cannot record anything without.
        ///
        /// Talk is the app's presented name while `spreed` is the identifier it has always had internally, which is also the key it advertises its ``Talk`` capability under.
        ///
        static let talkApp = "spreed"

        ///
        /// The apps installed on every deployed container, because the suites covering them cannot record anything without them.
        ///
        /// Neither the notes app nor the Talk app is part of a Nextcloud installation, so without this the endpoints behind ``Server/notes()`` and ``Server/conversations()`` would not exist, those suites would capture nothing but a not found response, and `SearchTests` would miss the search providers of both apps. Recording therefore depends on the Nextcloud app store being reachable, which serves the newest release compatible with the server version deployed. That also means the fixtures of those six suites track a release of their app rather than a release of the server, which is why their assertions rest on state ``FixtureProvisioner`` seeds instead of on whatever the app creates by itself.
        ///
        /// They are declared through ``NextcloudConfiguration/enabledApps``, so ``NextcloudContainerManager/deploy(configuration:)`` installs and enables them before returning, under the app store allowance of ``NextcloudContainerManager/defaultAppInstallationTimeout``. Everything after deployment can therefore assume both apps are already answering, which each of them is nevertheless probed for.
        ///
        static let installedApps = [notesApp, talkApp]

        ///
        /// The identifier of the Assistant app, which `AssistantTests` cannot record anything without.
        ///
        /// It is installed only where ``ServerVersion/recordsAssistant`` says so rather than being part of ``installedApps``, because an answer also needs what ``prepareAssistant(version:in:)`` sets up.
        ///
        static let assistantApp = "assistant"

        ///
        /// How long to keep retrying a readiness probe before giving up.
        ///
        /// These bound warm-up rather than work: ``NextcloudContainerManager/deploy(configuration:)`` returns once `status.php` reports the instance installed, which it does well before every part of it is serving. The notes API has been observed answering within a second or two while the account's WebDAV endpoint kept refusing the very same credentials for upwards of a minute, so the allowance is generous and each wait logs what it actually cost.
        ///
        static let readinessTimeout: TimeInterval = 300

        ///
        /// Apps disabled on every deployed container to keep responses deterministic and to make ``NextcloudContainerManager/deploy(configuration:)`` wait until the instance is ready.
        ///
        static let disabledApps = [
            "bruteforcesettings",
            // Disabling the dashboard takes it out of the running for the user's default app, which the default `defaultapp` order of "dashboard,files" would otherwise give it. Which app ends up default is asserted by `NavigationTests`; since Talk joined ``installedApps`` that is Talk, which registers itself ahead of everything else with a negative navigation order.
            "dashboard",
            "firstrunwizard",
            "nextcloud_announcements",
            "password_policy",
        ]

        ///
        /// The root of the Swift package, used as the working directory for the spawned `swift` invocations.
        ///
        let packageDirectory: URL

        ///
        /// When set, only tests whose identifier contains this substring are recorded.
        ///
        let filter: String?

        ///
        /// Whether to leave the container running after recording instead of tearing it down.
        ///
        let keepRunning: Bool

        ///
        /// Whether to provision and reset the baseline data, which can be skipped for server-only suites.
        ///
        let provisionBaseline: Bool

        ///
        /// Record the given server versions and, unless disabled, verify the captures afterwards.
        ///
        func record(versions: [String], verify: Bool) async throws {
            let tests = try recordableTests()
            log("Recording \(tests.count) test(s) across \(versions.count) version(s): \(versions.joined(separator: ", "))")

            for version in versions {
                try await record(version: version, tests: tests)
            }

            guard verify else {
                log("Skipping verification. Run `swift test` to validate the recorded fixtures.")
                return
            }

            log("Verifying recorded fixtures by replaying them without a server…")
            let status = try runSwift(["test"], environment: cleanEnvironment, streamingOutput: true)

            guard status == 0 else {
                throw FixtureRecordingError.verificationFailed
            }

            log("Verification passed.")
        }

        // MARK: - Private

        ///
        /// Record all tests against a freshly deployed container for a single version.
        ///
        private func record(version: String, tests: [String]) async throws {
            log("Deploying nextcloud:\(version)…")
            let recordsAssistant = ServerVersion(rawValue: version)?.recordsAssistant == true
            let container = try await NextcloudContainerManager.deploy(configuration: NextcloudConfiguration(tag: version, disabledApps: Self.disabledApps, enabledApps: Self.installedApps + (recordsAssistant ? [Self.assistantApp] : [])))
            log("Container ready at http://localhost:\(container.port) (id \(container.id.prefix(12))).")

            do {
                let address = URL(string: "http://localhost:\(container.port)/")!
                let server = Server(address: address, password: "admin", user: "admin", userAgent: "RainmakerFixtures")

                // Provisioning is the first thing to touch WebDAV, so this is where the wait for it belongs.
                _ = try await waitUntil("the account's WebDAV endpoint") { try await server.info("/") }

                // The Talk app is probed the same way, because its own endpoint is what the conversation fixtures depend on and it answers at its own pace.
                _ = try await waitUntil("the \(Self.talkApp) app") { try await server.conversations() }

                if recordsAssistant {
                    log("Installing AI providers with canned answers…")
                    try await prepareAssistant(version: version, in: container)
                }

                let notesFolder = try await resolveNotesFolder(on: server)
                log("The \(Self.notesApp) app stores notes in \"\(notesFolder)\".")

                let baselineDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("rainmaker-baseline-\(version)")
                let provisioner = FixtureProvisioner(server: server, baselineDirectory: baselineDirectory, notesFolder: notesFolder)

                if provisionBaseline {
                    log("Provisioning baseline data…")
                    try await provisioner.provision()
                }

                for test in tests {
                    if provisionBaseline {
                        try await provisioner.reset()
                        try await provisioner.applyPrecondition(forTest: test)
                    }

                    log("Recording \(version) → \(test)…")
                    let status = try runSwift(["test", "--skip-build", "--no-parallel", "--filter", "\(regexEscaped(test))\\("], environment: recordingEnvironment(version: version, port: container.port), streamingOutput: false)

                    // A failing assertion during recording is surfaced but does not abort the run: the fixture was written before the assertion and the discrepancy is informative.
                    if status != 0 {
                        log("⚠️  \(test) did not pass against the live server (exit \(status)). The fixture was still captured; review it.")
                    }
                }
            } catch {
                // A failed run is the one worth inspecting, so a container asked to be kept is kept even then.
                if keepRunning {
                    log("Leaving the failed container running at http://localhost:\(container.port) (id \(container.id.prefix(12))).")
                } else {
                    try? await NextcloudContainerManager.delete(container.id)
                }

                throw error
            }

            if keepRunning {
                log("Leaving container running at http://localhost:\(container.port) (id \(container.id.prefix(12))).")
            } else {
                log("Tearing down container…")
                try await NextcloudContainerManager.delete(container.id)
            }
        }

        ///
        /// Give Nextcloud Assistant something to answer with: the AI providers of the server's app `testing`, whose answers are canned, and a worker which runs the tasks at once instead of with the next background job.
        ///
        /// Releases of the server leave that app out, so it comes from the source of the very same release, which makes recording depend on GitHub being reachable.
        ///
        private func prepareAssistant(version: String, in container: NextcloudContainer) async throws {
            let download = "set -o pipefail; curl -fsSL https://codeload.github.com/nextcloud/server/tar.gz/refs/tags/v\(version) | tar -xz -C custom_apps --strip-components=2 server-\(version)/apps/testing"
            try await NextcloudContainerManager.runExec(["bash", "-c", download], timeout: Self.readinessTimeout, inContainer: container.id)
            try await NextcloudContainerManager.enableApp("testing", inContainer: container.id)
            try await NextcloudContainerManager.runExec(["php", "occ", "taskprocessing:worker"], waitsForExit: false, inContainer: container.id)
        }

        ///
        /// Enumerate the recordable test identifiers via `swift test list`, filtered to the network suites and any `--filter` substring.
        ///
        /// Identifiers are returned in the `Suite/method` form which is both a valid `--filter` argument and stable across server versions.
        /// The listing builds the tests, which is why every recording runs them with `--skip-build`.
        ///
        private func recordableTests() throws -> [String] {
            let output = try captureSwift(["test", "list"])

            return output
                .split(separator: "\n")
                .map(String.init)
                .compactMap { line -> String? in
                    // Lines look like "RainmakerTests.DeleteTests/file(_:)".
                    guard let slash = line.firstIndex(of: "/") else {
                        return nil
                    }

                    let suite = String(line[..<slash].split(separator: ".").last ?? "")

                    guard Self.recordableSuites.contains(suite) else {
                        return nil
                    }

                    let method = String(line[line.index(after: slash)...].prefix { $0 != "(" })
                    let identifier = "\(suite)/\(method)"

                    if let filter, identifier.contains(filter) == false {
                        return nil
                    }

                    return identifier
                }
        }

        ///
        /// The process environment for a recording run, layering the recording variables over the inherited environment.
        ///
        private func recordingEnvironment(version: String, port: UInt) -> [String: String] {
            var environment = ProcessInfo.processInfo.environment
            environment["RAINMAKER_FIXTURE_RECORD"] = "1"
            environment["RAINMAKER_FIXTURE_SERVER"] = "http://localhost:\(port)/"
            environment["RAINMAKER_FIXTURE_VERSION"] = version
            return environment
        }

        ///
        /// The inherited environment with any recording variables removed, used for enumeration and verification so they replay instead of record.
        ///
        private var cleanEnvironment: [String: String] {
            var environment = ProcessInfo.processInfo.environment
            environment["RAINMAKER_FIXTURE_RECORD"] = nil
            environment["RAINMAKER_FIXTURE_SERVER"] = nil
            environment["RAINMAKER_FIXTURE_VERSION"] = nil
            return environment
        }

        ///
        /// Escape regular-expression metacharacters so a test identifier can be passed verbatim to `swift test --filter`.
        ///
        /// The escaped identifier is anchored by the caller with the opening parenthesis of the test's argument list, because `--filter` matches a substring of the full test identifier. Without that anchor, recording `NotesTests/fetch` would also run `fetchNone` and every other test whose name it prefixes, against a precondition established for a different test, which both fails those tests and captures wrong fixtures for them.
        ///
        private func regexEscaped(_ identifier: String) -> String {
            let metacharacters = Set("\\.^$|?*+()[]{}")
            return String(identifier.flatMap { metacharacters.contains($0) ? ["\\", $0] : [$0] })
        }

        ///
        /// Look up the folder the notes app stores notes in, which the baseline has to seed its notes into.
        ///
        /// Asking rather than assuming is what makes the seeded notes visible at all. The app derives its notes folder from the account's language, so it is not a fixed name — these containers have been observed reporting both `"Notes"` and `"Notizen"` — and it persists whatever it resolved the first time it is asked about notes. Recording used to work only as long as the baseline happened to exist before anything reached the notes API, and silently captured empty note lists when it did not.
        ///
        /// It is retried because ``NextcloudContainerManager/deploy(configuration:)`` returning means the app is installed and enabled, not that the running web server serves it yet. The first request after a deployment has been observed answering with a not found error for a moment, so what is waited out here is that window rather than the installation, which the deployment already covered.
        ///
        private func resolveNotesFolder(on server: Server) async throws -> String {
            try await waitUntil("the \(Self.notesApp) app") { try await server.notesSettings().notesPath }
        }

        ///
        /// Retry a probe until it succeeds or ``readinessTimeout`` passes.
        ///
        /// A freshly deployed instance serves its parts at slightly different moments, and `status.php` reporting it installed is not a promise that any particular one of them answers yet. Each probe is therefore the very request the recording is about to depend on, so that what is waited for and what is needed cannot drift apart.
        ///
        /// - Parameters:
        ///     - subject: What is being waited for, named for the error raised when it never answers.
        ///     - probe: The request to retry, whose failure is taken as "not yet" rather than as a verdict.
        ///
        private func waitUntil<Value>(_ subject: String, probe: () async throws -> Value) async throws -> Value {
            let start = Date()
            let deadline = start.addingTimeInterval(Self.readinessTimeout)
            var lastReason = "it never answered"
            var attempts = 0

            while Date() < deadline {
                do {
                    let value = try await probe()

                    // Silent when it answered straight away, so only a warm-up worth knowing about is reported.
                    if attempts > 0 {
                        log("Waited \(Int(Date().timeIntervalSince(start)))s for \(subject).")
                    }

                    return value
                } catch {
                    lastReason = "\(error)"
                    attempts += 1
                }

                try await Task.sleep(nanoseconds: 1_000_000_000)
            }

            throw FixtureRecordingError.serverNotReady(subject: subject, reason: lastReason)
        }

        ///
        /// Run `swift` with the given arguments and return the exit status, optionally streaming its output to the console.
        ///
        @discardableResult
        private func runSwift(_ arguments: [String], environment: [String: String], streamingOutput: Bool) throws -> Int32 {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["swift"] + arguments
            process.currentDirectoryURL = packageDirectory
            process.environment = environment

            if streamingOutput == false {
                // Quiet recording runs keep the progress log readable; failures are reported by exit status.
                process.standardOutput = FileHandle.nullDevice
            }

            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        }

        ///
        /// Run `swift` with the given arguments and return its captured standard output.
        ///
        private func captureSwift(_ arguments: [String]) throws -> String {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["swift"] + arguments
            process.currentDirectoryURL = packageDirectory
            process.environment = cleanEnvironment

            let pipe = Pipe()
            process.standardOutput = pipe

            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            return String(data: data, encoding: .utf8) ?? ""
        }

        ///
        /// Emit a progress line to standard error so it is not mixed into captured output.
        ///
        private func log(_ message: String) {
            FileHandle.standardError.write(Data("[record-fixtures] \(message)\n".utf8))
        }
    }
#endif
