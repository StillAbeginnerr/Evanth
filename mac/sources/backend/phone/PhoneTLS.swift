// The self-signed certificate behind the encrypted phone port; the phone pins its fingerprint.
import AppKit
import CryptoKit

/// A self-signed certificate for the iPhone connection, made once with the system's openssl and kept in
/// ~/Library/Application Support/Jarvis/phone-tls.p12. The iPhone pins its fingerprint from the pairing code.
enum PhoneTLS {
    private static let pass = "jarvis-local"
    private static var file: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Jarvis/phone-tls.p12")
    }

    static func identity() -> (SecIdentity, String)? {
        if !FileManager.default.fileExists(atPath: file.path), !make() { return nil }
        guard let data = try? Data(contentsOf: file) else { return nil }
        var opts: [String: Any] = [kSecImportExportPassphrase as String: pass]
        if #available(macOS 15.0, *) { opts[kSecImportToMemoryOnly as String] = true }
        var items: CFArray?
        guard SecPKCS12Import(data as CFData, opts as CFDictionary, &items) == errSecSuccess,
              let first = (items as? [[String: Any]])?.first,
              let ref = first[kSecImportItemIdentity as String] else { return nil }
        let identity = ref as! SecIdentity
        var cert: SecCertificate?
        guard SecIdentityCopyCertificate(identity, &cert) == errSecSuccess, let cert else { return nil }
        return (identity, PhoneSigning.hex(SHA256.hash(data: SecCertificateCopyData(cert) as Data)))
    }

    private static func make() -> Bool {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("jarvis-tls-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let key = tmp.appendingPathComponent("key.pem").path, crt = tmp.appendingPathComponent("cert.pem").path
        func ssl(_ args: [String]) -> Bool {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
            p.arguments = args
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return false }
            p.waitUntilExit()
            return p.terminationStatus == 0
        }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard ssl(["req", "-x509", "-newkey", "rsa:2048", "-keyout", key, "-out", crt, "-days", "3650", "-nodes",
                   "-subj", "/CN=Jarvis on this Mac"]),
              ssl(["pkcs12", "-export", "-inkey", key, "-in", crt, "-out", file.path, "-passout", "pass:\(pass)"]) else { return false }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        return true
    }
}
