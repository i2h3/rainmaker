// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
@testable import Rainmaker
import Testing

///
/// Decoding of the ``Assistant`` capability and its version comparison.
///
@Suite("Assistant Capability") struct AssistantCapabilityTests {
    ///
    /// Decode an ``Assistant`` from the JSON of its capability object.
    ///
    private func decode(_ json: String) throws -> Assistant {
        try JSONDecoder().decode(Assistant.self, from: Data(json.utf8))
    }

    @Test("Decodes version and enabled flag")
    func decodesFields() throws {
        let assistant = try decode(#"{"version":"4.3.0","enabled":true}"#)
        #expect(assistant.version == "4.3.0")
        #expect(assistant.isEnabled)
    }

    @Test("A missing enabled flag means disabled")
    func missingEnabledFlag() throws {
        let assistant = try decode(#"{"version":"4.3.0"}"#)
        #expect(assistant.isEnabled == false)
    }

    @Test("Looked up from a capability set")
    func lookup() throws {
        let raw = Data(#"{"core":{"pollinterval":60},"assistant":{"version":"2.14.0","enabled":true}}"#.utf8)
        let capabilities = CapabilitySet(version: Version(major: 35, minor: 0, micro: 4, string: "35.0.4", edition: "", extendedSupport: false), raw: raw)
        let assistant = try #require(try capabilities.get(Assistant.self))
        #expect(assistant.version == "2.14.0")
    }

    @Test("Compares releases numerically")
    func versionComparison() throws {
        let assistant = try decode(#"{"version":"4.10.0","enabled":true}"#)
        #expect(assistant.isAppVersion(atLeast: "4.3.0"))
        #expect(assistant.isAppVersion(atLeast: "4.10.0"))
        #expect(assistant.isAppVersion(atLeast: "4.11") == false)
        #expect(Assistant(version: nil, isEnabled: true).isAppVersion(atLeast: "1.0") == false)
    }
}
