// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import Foundation

///
/// One of the two avatar edge lengths a Nextcloud server actually serves.
///
/// The endpoint behind ``Server/userAvatar(_:size:darkTheme:)`` takes a pixel size in its path but serves only two: it answers any size up to 64 with 64 and any larger one with 512, and logs every other value as a deprecated request.
/// Modeling the two, rather than accepting an arbitrary integer, stops a caller from asking for 128 and quietly receiving 512.
///
public enum AvatarSize: Int, Sendable, CaseIterable {
    ///
    /// The 64 pixel variant, which the server serves for any requested size up to and including 64.
    ///
    /// It is sharp up to 64 pixels, which is 32 points on a display with two pixels per point and 21 points on one with three, such as that of most iPhones.
    /// Ask for ``large`` wherever an avatar is drawn bigger than that.
    ///
    case small = 64

    ///
    /// The 512 pixel variant, which the server serves for any requested size above 64.
    ///
    case large = 512
}
