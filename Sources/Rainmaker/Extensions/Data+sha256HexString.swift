// SPDX-FileCopyrightText: 2026 Iva Horn
// SPDX-License-Identifier: MIT

import CryptoKit
import Foundation

extension Data {
    ///
    /// The SHA-256 digest of this data as a lowercase hexadecimal string of 64 characters.
    ///
    /// ``Server/draftName(for:size:modification:)`` derives the name of a draft from this, so that the same version of a file sent into the same conversation always gets the same name.
    /// It lives here rather than inline so that the derivation cannot drift between the places which need it, and it is deliberately not the general purpose hashing `Hasher` offers, whose results change from one process to the next.
    ///
    var sha256HexString: String {
        SHA256.hash(data: self).map { String(format: "%02x", $0) }.joined()
    }
}
