// Request signatures: HMAC-SHA256 with the access code, so the code itself never travels.
// Must match PhoneSigning in mac/sources/PhoneRelay.swift on the Mac.
import CryptoKit
import Foundation

enum Signing {
    static func hex<D: Sequence>(_ bytes: D) -> String where D.Element == UInt8 {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// method, request target (path and query, as sent), unix time, nonce and the body's SHA-256, one per line.
    static func signature(token: String, method: String, target: String, time: String, nonce: String, body: Data) -> String {
        let canonical = [method.uppercased(), target, time, nonce, hex(SHA256.hash(data: body))].joined(separator: "\n")
        return hex(HMAC<SHA256>.authenticationCode(for: Data(canonical.utf8), using: SymmetricKey(data: Data(token.utf8))))
    }

    static func headers(token: String, method: String, target: String, body: Data,
                        now: Date = Date(), nonce: String = UUID().uuidString) -> [String: String] {
        let time = String(Int(now.timeIntervalSince1970))
        return ["X-Jarvis-Time": time, "X-Jarvis-Nonce": nonce,
                "X-Jarvis-Signature": signature(token: token, method: method, target: target, time: time, nonce: nonce, body: body)]
    }

    /// SHA-256 of a certificate's DER bytes, lowercase hex: what the pairing code's `fp` holds.
    static func fingerprint(_ der: Data) -> String { hex(SHA256.hash(data: der)) }
}
