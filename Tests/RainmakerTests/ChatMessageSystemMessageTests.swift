// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation
import Rainmaker
import Testing

///
/// About decoding and encoding ``ChatMessage/SystemMessage``, which tells what a system message of a Talk conversation announces.
///
/// These tests need neither a server nor response fixtures, because the server sends a plain string.
/// The known values are those the Talk app 21 to 25 sends, taken from its source code because its documentation lacks some of them.
///
@Suite("Chat Message System Message") struct ChatMessageSystemMessageTests {
    @Test("Decodes every known value into the case named after it", arguments: [
        "audio_recording_started",
        "audio_recording_stopped",
        "avatar_removed",
        "avatar_set",
        "breakout_rooms_started",
        "breakout_rooms_stopped",
        "call_ended",
        "call_ended_everyone",
        "call_joined",
        "call_left",
        "call_missed",
        "call_started",
        "call_tried",
        "circle_added",
        "circle_removed",
        "conversation_created",
        "conversation_renamed",
        "description_removed",
        "description_set",
        "federated_user_added",
        "federated_user_removed",
        "group_added",
        "group_removed",
        "guest_moderator_demoted",
        "guest_moderator_promoted",
        "guests_allowed",
        "guests_disallowed",
        "history_cleared",
        "listable_all",
        "listable_none",
        "listable_users",
        "lobby_non_moderators",
        "lobby_none",
        "lobby_timer_reached",
        "matterbridge_config_added",
        "matterbridge_config_disabled",
        "matterbridge_config_edited",
        "matterbridge_config_enabled",
        "matterbridge_config_removed",
        "message_deleted",
        "message_edited",
        "message_expiration_disabled",
        "message_expiration_enabled",
        "message_pinned",
        "message_unpinned",
        "moderator_demoted",
        "moderator_promoted",
        "owner_demoted",
        "owner_promoted",
        "password_removed",
        "password_set",
        "phone_added",
        "phone_removed",
        "poll_closed",
        "poll_voted",
        "preserve_conversation",
        "preserve_conversation_off",
        "reaction",
        "reaction_deleted",
        "reaction_revoked",
        "read_only",
        "read_only_off",
        "recording_failed",
        "recording_started",
        "recording_stopped",
        "thread_created",
        "thread_renamed",
        "user_added",
        "user_removed",
    ])
    func known(value: String) throws {
        let systemMessage = try decode(value)
        let words = value.split(separator: "_")
        let caseName = words[0] + words.dropFirst().map(\.capitalized).joined()

        #expect(caseName == "\(systemMessage)")
        #expect(try encode(systemMessage) == value)
    }

    @Test("Keeps the value of an unknown system message")
    func unknown() throws {
        let systemMessage = try decode("robot_added")

        #expect(systemMessage == .custom("robot_added"))
        #expect(try encode(systemMessage) == "robot_added")
    }

    @Test("A plain message announces nothing, even after encoding and decoding it")
    func plain() throws {
        let message = ChatMessage(id: 1, actorType: "users", actorId: "alice", actorDisplayName: "Alice", timestamp: Date(timeIntervalSince1970: 1_700_000_000), message: "Hello")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970

        #expect(message.systemMessage == nil)
        #expect(try JSONDecoder().decode(ChatMessage.self, from: encoder.encode(message)) == message)
    }

    ///
    /// Decode the system message the server sends as `value`.
    ///
    private func decode(_ value: String) throws -> ChatMessage.SystemMessage {
        try #require(JSONDecoder().decode([ChatMessage.SystemMessage].self, from: JSONEncoder().encode([value])).first)
    }

    ///
    /// Encode `systemMessage` and return the string which stands for it in the JSON document.
    ///
    private func encode(_ systemMessage: ChatMessage.SystemMessage) throws -> String {
        try #require(JSONDecoder().decode([String].self, from: JSONEncoder().encode([systemMessage])).first)
    }
}
