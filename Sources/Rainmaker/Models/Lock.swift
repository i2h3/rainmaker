// SPDX-FileCopyrightText: 2025 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// The lock on an ``Item``, with one case for each kind of lock the server knows and with what the server tells about this kind.
///
/// See the [files_lock](https://github.com/nextcloud/files_lock) server app for further information.
///
/// An item in a federated share can be locked on the server it comes from.
/// Then ``User/id`` of the owner is empty, and the display name ends with the host of that server, such as "Alice@cloud.example.com".
///
/// The enum is marked as nonexhaustive, so a later minor version can add cases, and a switch in another package needs `@unknown default`.
///
@nonexhaustive
public enum Lock: Model, Hashable {
    ///
    /// A user locked the item by hand.
    ///
    /// This corresponds to a `0` in the `nc:lock-owner-type`.
    ///
    /// - Parameters:
    ///     - owner: The user who locked the item.
    ///     - time: When the item was locked.
    ///     - timeOut: When the lock ends, or `nil` when it lasts until somebody removes it.
    ///
    case user(owner: User, time: Date, timeOut: Date?)

    ///
    /// An app locked the item, for example while somebody edits it in Nextcloud Office or Text.
    ///
    /// The server does not tell who edits the item, so this has no owner.
    ///
    /// This corresponds to a `1` in the `nc:lock-owner-type`.
    ///
    /// - Parameters:
    ///     - editor: The identifier of the app, which lets a client offer to join the editing session on the web or through direct editing, or `nil` when the server does not tell it.
    ///     - name: The name of the app to show to the user, or `nil` when the server does not know it.
    ///     - time: When the item was locked.
    ///     - timeOut: When the lock ends, or `nil` when it lasts until the app removes it.
    ///
    case app(editor: String?, name: String?, time: Date, timeOut: Date?)

    ///
    /// A WebDAV client locked the item with a `LOCK` request and holds the token which unlocks it.
    ///
    /// This corresponds to a `2` in the `nc:lock-owner-type`.
    ///
    /// - Parameters:
    ///     - owner: The user the client is logged in as, whose display name is what the client called itself or what the server calls the client, such as "Alice (Desktop client)".
    ///     - time: When the item was locked.
    ///     - timeOut: When the lock ends, or `nil` when it lasts until the client removes it.
    ///
    case token(owner: User, time: Date, timeOut: Date?)
}
