// Where the Mac is, how to reach it securely, and the access code.
// The address lives in the shared App Group defaults; the code lives in the Keychain (shared with the Share extension).
import Foundation
import Security

struct Pairing: Equatable, Sendable {
    var host: String
    var port: Int
    var token: String
    /// The Mac's encrypted port (newer Macs). With a fingerprint, the connection is pinned to that certificate.
    var tlsPort: Int?
    /// SHA-256 of the Mac's TLS certificate, lowercase hex.
    var fingerprint: String?

    static let defaultPort = 51789
    static let defaultTLSPort = 51790

    /// Reads `jarvis://pair?host=…&port=…&token=…[&tls=…&fp=…]`, the link in the QR code under Jarvis → Settings → iPhone.
    init?(link: String) {
        guard let c = URLComponents(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme == "jarvis", c.host == "pair" else { return nil }
        func q(_ k: String) -> String? { c.queryItems?.first { $0.name == k }?.value }
        guard let host = q("host"), !host.isEmpty, let token = q("token"), !token.isEmpty else { return nil }
        let fp = q("fp")?.lowercased().filter(\.isHexDigit)
        self.init(host: host, port: Int(q("port") ?? "") ?? Self.defaultPort, token: token,
                  tlsPort: Int(q("tls") ?? ""), fingerprint: (fp?.count == 64) ? fp : nil)
    }

    init(host: String, port: Int, token: String, tlsPort: Int? = nil, fingerprint: String? = nil) {
        self.host = Pairing.normalize(host)
        self.port = port
        self.token = token
        self.tlsPort = tlsPort
        self.fingerprint = fingerprint
    }

    /// "My-Mac" → "My-Mac.local". IP addresses and full names are kept as they are.
    static func normalize(_ host: String) -> String {
        let h = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if h.contains(".") || h.contains(":") || h.isEmpty { return h }
        return h + ".local"
    }

    /// Encrypted when the Mac has a TLS port; otherwise the plain port (older Macs).
    var usesTLS: Bool { tlsPort != nil }

    var baseURL: URL? {
        let h = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host   // IPv6 literals need brackets
        if let tlsPort { return URL(string: "https://\(h):\(tlsPort)") }
        return URL(string: "http://\(h):\(port)")
    }

    // MARK: Saved pairing

    private static let hostKey = "pair.host", portKey = "pair.port", tlsKey = "pair.tls", fpKey = "pair.fp", account = "jarvis.token"

    static func load() -> Pairing? {
        let d = SharedStore.defaults
        if let host = d.string(forKey: hostKey), let token = Keychain.read(account) {
            let port = d.integer(forKey: portKey)
            let tls = d.integer(forKey: tlsKey)
            return Pairing(host: host, port: port == 0 ? defaultPort : port, token: token,
                           tlsPort: tls == 0 ? nil : tls, fingerprint: d.string(forKey: fpKey))
        }
        // Pairings saved by earlier versions: app-only defaults and Keychain. Move them to the shared ones.
        let old = UserDefaults.standard
        guard let host = old.string(forKey: hostKey), let token = Keychain.read(account, legacy: true) else { return nil }
        let port = old.integer(forKey: portKey)
        let p = Pairing(host: host, port: port == 0 ? defaultPort : port, token: token)
        p.save()
        return p
    }

    func save() {
        let d = SharedStore.defaults
        d.set(host, forKey: Self.hostKey)
        d.set(port, forKey: Self.portKey)
        d.set(tlsPort ?? 0, forKey: Self.tlsKey)
        d.set(fingerprint, forKey: Self.fpKey)
        Keychain.write(Self.account, token)
    }

    static func forget() {
        for d in [SharedStore.defaults, UserDefaults.standard] {
            for k in [hostKey, portKey, tlsKey, fpKey] { d.removeObject(forKey: k) }
        }
        Keychain.delete(account)
        Keychain.delete(account, legacy: true)
    }
}

/// The access code in the Keychain, in an access group the Share extension can read.
/// If the group isn't available (an unsigned simulator build), it falls back to the app's own Keychain.
enum Keychain {
    private static let service = "local.jarvis.phone"

    private static var group: String? {
        let g = Bundle.main.object(forInfoDictionaryKey: "JarvisKeychainGroup") as? String
        return (g?.isEmpty == false && g?.contains("$(") == false) ? g : nil
    }

    private static func query(_ account: String, group: String?) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        if let group { q[kSecAttrAccessGroup as String] = group }
        return q
    }

    static func read(_ account: String, legacy: Bool = false) -> String? {
        for g in legacy ? [nil] : [group, nil] {
            var q = query(account, group: g)
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var out: AnyObject?
            if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data {
                return String(data: data, encoding: .utf8)
            }
        }
        return nil
    }

    static func write(_ account: String, _ value: String) {
        delete(account)
        for g in [group, nil] {
            var q = query(account, group: g)
            q[kSecValueData as String] = Data(value.utf8)
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            if SecItemAdd(q as CFDictionary, nil) == errSecSuccess { return }
        }
    }

    static func delete(_ account: String, legacy: Bool = false) {
        SecItemDelete(query(account, group: legacy ? nil : group) as CFDictionary)
        if !legacy { SecItemDelete(query(account, group: nil) as CFDictionary) }
    }
}
