// Request signatures from the iPhone app (HMAC-SHA256). Must match ios/shared/Signing.swift.
import AppKit
import CryptoKit

/// HMAC-SHA256 request signatures. The iPhone app computes the same thing (ios/shared/Signing.swift).
enum PhoneSigning {
    static func hex<D: Sequence>(_ bytes: D) -> String where D.Element == UInt8 { bytes.map { String(format: "%02x", $0) }.joined() }

    static func signature(token: String, method: String, target: String, time: String, nonce: String, body: Data) -> String {
        let canonical = [method.uppercased(), target, time, nonce, hex(SHA256.hash(data: body))].joined(separator: "\n")
        return hex(HMAC<SHA256>.authenticationCode(for: Data(canonical.utf8), using: SymmetricKey(data: Data(token.utf8))))
    }
}
