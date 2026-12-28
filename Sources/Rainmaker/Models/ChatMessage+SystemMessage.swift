// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

public extension ChatMessage {
    ///
    /// What a system message of a Nextcloud Talk conversation announces, as ``ChatMessage/systemMessage`` carries it.
    ///
    /// The documentation of every case names the server's value for it in parentheses, which is also its ``rawValue``. A value this library does not know becomes ``custom(_:)``, so that a single message of a newer release of the Talk app cannot fail the loading of all others.
    ///
    /// Talk's own documentation lists `file_shared` and `object_shared` as well, but the server does not send a shared file or object as a system message, so ``ChatMessage/systemMessage`` is `nil` for it.
    ///
    /// The enum is marked as nonexhaustive, so a later minor version can add cases, and a switch in another package needs `@unknown default`.
    ///
    @nonexhaustive
    enum SystemMessage: Codable, Hashable, Sendable {
        ///
        /// Somebody or the server itself created the conversation (`conversation_created`).
        ///
        case conversationCreated

        ///
        /// Somebody renamed the conversation (`conversation_renamed`).
        ///
        case conversationRenamed

        ///
        /// Somebody set the description of the conversation (`description_set`).
        ///
        case descriptionSet

        ///
        /// Somebody removed the description of the conversation (`description_removed`).
        ///
        case descriptionRemoved

        ///
        /// Somebody set the picture of the conversation (`avatar_set`).
        ///
        case avatarSet

        ///
        /// Somebody removed the picture of the conversation (`avatar_removed`).
        ///
        case avatarRemoved

        ///
        /// Somebody started a call (`call_started`).
        ///
        case callStarted

        ///
        /// Somebody joined the call (`call_joined`).
        ///
        case callJoined

        ///
        /// Somebody left the call (`call_left`).
        ///
        case callLeft

        ///
        /// The call ended (`call_ended`).
        ///
        case callEnded

        ///
        /// The call was ended for everyone, by a moderator or because it reached the longest duration the server allows (`call_ended_everyone`).
        ///
        case callEndedEveryone

        ///
        /// The account missed a call of a one-to-one conversation (`call_missed`).
        ///
        case callMissed

        ///
        /// The account called somebody in a one-to-one conversation who did not answer (`call_tried`).
        ///
        case callTried

        ///
        /// Somebody locked the conversation, so that nobody can write into it (`read_only`).
        ///
        case readOnly

        ///
        /// Somebody unlocked the conversation (`read_only_off`).
        ///
        case readOnlyOff

        ///
        /// Somebody limited the conversation to its participants, so that nobody else can find it (`listable_none`).
        ///
        case listableNone

        ///
        /// Somebody opened the conversation to the registered users of the server (`listable_users`).
        ///
        case listableUsers

        ///
        /// Somebody opened the conversation to the registered users of the server and to those of its Guests app (`listable_all`).
        ///
        case listableAll

        ///
        /// Somebody turned on the lobby, so that only moderators can enter the conversation (`lobby_non_moderators`).
        ///
        case lobbyNonModerators

        ///
        /// Somebody turned off the lobby, so that everyone can enter the conversation (`lobby_none`).
        ///
        case lobbyNone

        ///
        /// The lobby ended at the time set for it, so that everyone can enter the conversation (`lobby_timer_reached`).
        ///
        case lobbyTimerReached

        ///
        /// Somebody allowed guests in the conversation (`guests_allowed`).
        ///
        case guestsAllowed

        ///
        /// Somebody disallowed guests in the conversation (`guests_disallowed`).
        ///
        case guestsDisallowed

        ///
        /// Somebody set a password for the conversation (`password_set`).
        ///
        case passwordSet

        ///
        /// Somebody removed the password of the conversation (`password_removed`).
        ///
        case passwordRemoved

        ///
        /// Somebody protected the conversation, so that clients cannot delete it, clear its history or change whether guests and others can join it (`preserve_conversation`).
        ///
        case preserveConversation

        ///
        /// Somebody took back the protection ``preserveConversation`` announces (`preserve_conversation_off`).
        ///
        case preserveConversationOff

        ///
        /// Somebody added a user to the conversation, or a user joined it (`user_added`).
        ///
        case userAdded

        ///
        /// Somebody removed a user from the conversation, or a user left it (`user_removed`).
        ///
        case userRemoved

        ///
        /// Somebody added a group to the conversation (`group_added`).
        ///
        case groupAdded

        ///
        /// Somebody removed a group from the conversation (`group_removed`).
        ///
        case groupRemoved

        ///
        /// Somebody added a team, formerly called circle, to the conversation (`circle_added`).
        ///
        case circleAdded

        ///
        /// Somebody removed a team, formerly called circle, from the conversation (`circle_removed`).
        ///
        case circleRemoved

        ///
        /// Somebody invited a user of another server to the conversation, or this user accepted the invitation (`federated_user_added`).
        ///
        case federatedUserAdded

        ///
        /// Somebody removed a user of another server from the conversation, or this user left it or declined the invitation (`federated_user_removed`).
        ///
        case federatedUserRemoved

        ///
        /// Somebody added a phone number to the conversation (`phone_added`).
        ///
        case phoneAdded

        ///
        /// Somebody removed a phone number from the conversation (`phone_removed`).
        ///
        case phoneRemoved

        ///
        /// Somebody promoted a user to owner (`owner_promoted`).
        ///
        case ownerPromoted

        ///
        /// Somebody demoted a user from owner (`owner_demoted`).
        ///
        case ownerDemoted

        ///
        /// Somebody promoted a user to moderator (`moderator_promoted`).
        ///
        case moderatorPromoted

        ///
        /// Somebody demoted a user from moderator (`moderator_demoted`).
        ///
        case moderatorDemoted

        ///
        /// Somebody promoted a guest to moderator (`guest_moderator_promoted`).
        ///
        case guestModeratorPromoted

        ///
        /// Somebody demoted a guest from moderator (`guest_moderator_demoted`).
        ///
        case guestModeratorDemoted

        ///
        /// Somebody edited a message (`message_edited`). Talk asks clients not to show this system message.
        ///
        case messageEdited

        ///
        /// Somebody deleted a message (`message_deleted`). Talk asks clients not to show this system message. ``ChatMessage/isDeleted`` marks the deleted message itself.
        ///
        case messageDeleted

        ///
        /// Somebody pinned a message (`message_pinned`).
        ///
        case messagePinned

        ///
        /// Somebody unpinned a message, or the time it was pinned for ended (`message_unpinned`).
        ///
        case messageUnpinned

        ///
        /// Somebody set the time after which messages expire (`message_expiration_enabled`).
        ///
        case messageExpirationEnabled

        ///
        /// Somebody turned off the expiration of messages (`message_expiration_disabled`).
        ///
        case messageExpirationDisabled

        ///
        /// Somebody cleared the history of the conversation (`history_cleared`).
        ///
        case historyCleared

        ///
        /// Somebody created a thread (`thread_created`).
        ///
        case threadCreated

        ///
        /// Somebody renamed a thread (`thread_renamed`).
        ///
        case threadRenamed

        ///
        /// Somebody reacted to a message, with the emoji as the ``ChatMessage/message`` (`reaction`).
        ///
        case reaction

        ///
        /// A reaction which was taken back, sent in the place of its ``reaction`` (`reaction_deleted`).
        ///
        case reactionDeleted

        ///
        /// Somebody took back a reaction, which is what turns its ``reaction`` into ``reactionDeleted`` (`reaction_revoked`).
        ///
        case reactionRevoked

        ///
        /// Somebody voted in a poll (`poll_voted`).
        ///
        case pollVoted

        ///
        /// Somebody ended a poll (`poll_closed`).
        ///
        case pollClosed

        ///
        /// Somebody started the breakout rooms (`breakout_rooms_started`).
        ///
        case breakoutRoomsStarted

        ///
        /// Somebody stopped the breakout rooms (`breakout_rooms_stopped`).
        ///
        case breakoutRoomsStopped

        ///
        /// Somebody started a video recording of the call (`recording_started`).
        ///
        case recordingStarted

        ///
        /// Somebody stopped the video recording of the call (`recording_stopped`).
        ///
        case recordingStopped

        ///
        /// Somebody started an audio recording of the call (`audio_recording_started`).
        ///
        case audioRecordingStarted

        ///
        /// Somebody stopped the audio recording of the call (`audio_recording_stopped`).
        ///
        case audioRecordingStopped

        ///
        /// The video or audio recording of the call failed (`recording_failed`).
        ///
        case recordingFailed

        ///
        /// Somebody set up Matterbridge to synchronize the conversation with other chats (`matterbridge_config_added`).
        ///
        case matterbridgeConfigAdded

        ///
        /// Somebody changed the configuration of Matterbridge (`matterbridge_config_edited`).
        ///
        case matterbridgeConfigEdited

        ///
        /// Somebody removed the configuration of Matterbridge (`matterbridge_config_removed`).
        ///
        case matterbridgeConfigRemoved

        ///
        /// Somebody started Matterbridge (`matterbridge_config_enabled`).
        ///
        case matterbridgeConfigEnabled

        ///
        /// Somebody stopped Matterbridge (`matterbridge_config_disabled`).
        ///
        case matterbridgeConfigDisabled

        ///
        /// A system message this library does not know, carrying the server's value for it.
        ///
        /// A later version can give the value a case of its own, so compare ``rawValue`` to recognize it.
        ///
        case custom(String)

        ///
        /// The value the server uses for the system message.
        ///
        public var rawValue: String {
            switch self {
                case .conversationCreated:
                    "conversation_created"
                case .conversationRenamed:
                    "conversation_renamed"
                case .descriptionSet:
                    "description_set"
                case .descriptionRemoved:
                    "description_removed"
                case .avatarSet:
                    "avatar_set"
                case .avatarRemoved:
                    "avatar_removed"
                case .callStarted:
                    "call_started"
                case .callJoined:
                    "call_joined"
                case .callLeft:
                    "call_left"
                case .callEnded:
                    "call_ended"
                case .callEndedEveryone:
                    "call_ended_everyone"
                case .callMissed:
                    "call_missed"
                case .callTried:
                    "call_tried"
                case .readOnly:
                    "read_only"
                case .readOnlyOff:
                    "read_only_off"
                case .listableNone:
                    "listable_none"
                case .listableUsers:
                    "listable_users"
                case .listableAll:
                    "listable_all"
                case .lobbyNonModerators:
                    "lobby_non_moderators"
                case .lobbyNone:
                    "lobby_none"
                case .lobbyTimerReached:
                    "lobby_timer_reached"
                case .guestsAllowed:
                    "guests_allowed"
                case .guestsDisallowed:
                    "guests_disallowed"
                case .passwordSet:
                    "password_set"
                case .passwordRemoved:
                    "password_removed"
                case .preserveConversation:
                    "preserve_conversation"
                case .preserveConversationOff:
                    "preserve_conversation_off"
                case .userAdded:
                    "user_added"
                case .userRemoved:
                    "user_removed"
                case .groupAdded:
                    "group_added"
                case .groupRemoved:
                    "group_removed"
                case .circleAdded:
                    "circle_added"
                case .circleRemoved:
                    "circle_removed"
                case .federatedUserAdded:
                    "federated_user_added"
                case .federatedUserRemoved:
                    "federated_user_removed"
                case .phoneAdded:
                    "phone_added"
                case .phoneRemoved:
                    "phone_removed"
                case .ownerPromoted:
                    "owner_promoted"
                case .ownerDemoted:
                    "owner_demoted"
                case .moderatorPromoted:
                    "moderator_promoted"
                case .moderatorDemoted:
                    "moderator_demoted"
                case .guestModeratorPromoted:
                    "guest_moderator_promoted"
                case .guestModeratorDemoted:
                    "guest_moderator_demoted"
                case .messageEdited:
                    "message_edited"
                case .messageDeleted:
                    "message_deleted"
                case .messagePinned:
                    "message_pinned"
                case .messageUnpinned:
                    "message_unpinned"
                case .messageExpirationEnabled:
                    "message_expiration_enabled"
                case .messageExpirationDisabled:
                    "message_expiration_disabled"
                case .historyCleared:
                    "history_cleared"
                case .threadCreated:
                    "thread_created"
                case .threadRenamed:
                    "thread_renamed"
                case .reaction:
                    "reaction"
                case .reactionDeleted:
                    "reaction_deleted"
                case .reactionRevoked:
                    "reaction_revoked"
                case .pollVoted:
                    "poll_voted"
                case .pollClosed:
                    "poll_closed"
                case .breakoutRoomsStarted:
                    "breakout_rooms_started"
                case .breakoutRoomsStopped:
                    "breakout_rooms_stopped"
                case .recordingStarted:
                    "recording_started"
                case .recordingStopped:
                    "recording_stopped"
                case .audioRecordingStarted:
                    "audio_recording_started"
                case .audioRecordingStopped:
                    "audio_recording_stopped"
                case .recordingFailed:
                    "recording_failed"
                case .matterbridgeConfigAdded:
                    "matterbridge_config_added"
                case .matterbridgeConfigEdited:
                    "matterbridge_config_edited"
                case .matterbridgeConfigRemoved:
                    "matterbridge_config_removed"
                case .matterbridgeConfigEnabled:
                    "matterbridge_config_enabled"
                case .matterbridgeConfigDisabled:
                    "matterbridge_config_disabled"
                case let .custom(name):
                    name
            }
        }

        ///
        /// Create the system message the server names `rawValue`.
        ///
        public init(rawValue: String) {
            switch rawValue {
                case "conversation_created":
                    self = .conversationCreated
                case "conversation_renamed":
                    self = .conversationRenamed
                case "description_set":
                    self = .descriptionSet
                case "description_removed":
                    self = .descriptionRemoved
                case "avatar_set":
                    self = .avatarSet
                case "avatar_removed":
                    self = .avatarRemoved
                case "call_started":
                    self = .callStarted
                case "call_joined":
                    self = .callJoined
                case "call_left":
                    self = .callLeft
                case "call_ended":
                    self = .callEnded
                case "call_ended_everyone":
                    self = .callEndedEveryone
                case "call_missed":
                    self = .callMissed
                case "call_tried":
                    self = .callTried
                case "read_only":
                    self = .readOnly
                case "read_only_off":
                    self = .readOnlyOff
                case "listable_none":
                    self = .listableNone
                case "listable_users":
                    self = .listableUsers
                case "listable_all":
                    self = .listableAll
                case "lobby_non_moderators":
                    self = .lobbyNonModerators
                case "lobby_none":
                    self = .lobbyNone
                case "lobby_timer_reached":
                    self = .lobbyTimerReached
                case "guests_allowed":
                    self = .guestsAllowed
                case "guests_disallowed":
                    self = .guestsDisallowed
                case "password_set":
                    self = .passwordSet
                case "password_removed":
                    self = .passwordRemoved
                case "preserve_conversation":
                    self = .preserveConversation
                case "preserve_conversation_off":
                    self = .preserveConversationOff
                case "user_added":
                    self = .userAdded
                case "user_removed":
                    self = .userRemoved
                case "group_added":
                    self = .groupAdded
                case "group_removed":
                    self = .groupRemoved
                case "circle_added":
                    self = .circleAdded
                case "circle_removed":
                    self = .circleRemoved
                case "federated_user_added":
                    self = .federatedUserAdded
                case "federated_user_removed":
                    self = .federatedUserRemoved
                case "phone_added":
                    self = .phoneAdded
                case "phone_removed":
                    self = .phoneRemoved
                case "owner_promoted":
                    self = .ownerPromoted
                case "owner_demoted":
                    self = .ownerDemoted
                case "moderator_promoted":
                    self = .moderatorPromoted
                case "moderator_demoted":
                    self = .moderatorDemoted
                case "guest_moderator_promoted":
                    self = .guestModeratorPromoted
                case "guest_moderator_demoted":
                    self = .guestModeratorDemoted
                case "message_edited":
                    self = .messageEdited
                case "message_deleted":
                    self = .messageDeleted
                case "message_pinned":
                    self = .messagePinned
                case "message_unpinned":
                    self = .messageUnpinned
                case "message_expiration_enabled":
                    self = .messageExpirationEnabled
                case "message_expiration_disabled":
                    self = .messageExpirationDisabled
                case "history_cleared":
                    self = .historyCleared
                case "thread_created":
                    self = .threadCreated
                case "thread_renamed":
                    self = .threadRenamed
                case "reaction":
                    self = .reaction
                case "reaction_deleted":
                    self = .reactionDeleted
                case "reaction_revoked":
                    self = .reactionRevoked
                case "poll_voted":
                    self = .pollVoted
                case "poll_closed":
                    self = .pollClosed
                case "breakout_rooms_started":
                    self = .breakoutRoomsStarted
                case "breakout_rooms_stopped":
                    self = .breakoutRoomsStopped
                case "recording_started":
                    self = .recordingStarted
                case "recording_stopped":
                    self = .recordingStopped
                case "audio_recording_started":
                    self = .audioRecordingStarted
                case "audio_recording_stopped":
                    self = .audioRecordingStopped
                case "recording_failed":
                    self = .recordingFailed
                case "matterbridge_config_added":
                    self = .matterbridgeConfigAdded
                case "matterbridge_config_edited":
                    self = .matterbridgeConfigEdited
                case "matterbridge_config_removed":
                    self = .matterbridgeConfigRemoved
                case "matterbridge_config_enabled":
                    self = .matterbridgeConfigEnabled
                case "matterbridge_config_disabled":
                    self = .matterbridgeConfigDisabled
                default:
                    self = .custom(rawValue)
            }
        }

        ///
        /// Decode the system message from the server's value for it.
        ///
        public init(from decoder: any Decoder) throws {
            try self.init(rawValue: decoder.singleValueContainer().decode(String.self))
        }

        ///
        /// Encode the system message as the server's value for it.
        ///
        public func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }
    }
}
