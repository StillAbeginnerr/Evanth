// Signing in to Claude: an API key in the Keychain, or a Claude subscription through Claude Code.
import Foundation
import Security

enum Keychain {
    static let service = "local.jarvis.anthropic-api-key"
    /// Read the Keychain once per launch; macOS asks for permission on each read it doesn't trust.
    nonisolated(unsafe) private static var cache: String?

    static func get() -> String? {
        if let cache { return cache }
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let key = String(data: data, encoding: .utf8), !key.isEmpty else { return nil }
        cache = key
        // Save it again once from this (stably signed) build, so macOS trusts Jarvis for good.
        if !UserDefaults.standard.bool(forKey: "keychainResavedStableSigning") {
            set(key)
            UserDefaults.standard.set(true, forKey: "keychainResavedStableSigning")
        }
        return key
    }

    static func set(_ key: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(key.utf8)
        SecItemAdd(add as CFDictionary, nil)
        cache = key
    }
}

/// Signing in with a Claude Console account through Anthropic's `ant` CLI (`ant auth login`),
/// instead of pasting an API key. Billed to that Console account like an API key.
enum AntAuth {
    static var path: String? {
        ["/opt/homebrew/bin/ant", "/usr/local/bin/ant", NSHomeDirectory() + "/go/bin/ant"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    nonisolated(unsafe) private static var token: (value: String, at: Date)?

    /// A short-lived access token from the active `ant` sign-in (refreshed by `ant` when needed).
    static func accessToken() -> String? {
        if let token, Date().timeIntervalSince(token.at) < 300 { return token.value }
        guard let path else { return nil }
        let out = run(path, ["auth", "print-credentials", "--access-token"])
        guard out.status == 0, !out.text.isEmpty, !out.text.hasPrefix("{"), !out.text.contains(" ") else { return nil }
        token = (out.text, Date())
        return out.text
    }

    /// Opens the browser to sign in. Returns once you've approved (or after it times out).
    static func login() -> Bool {
        guard let path else { return false }
        token = nil
        return run(path, ["auth", "login"]).status == 0
    }

    static func logout() {
        guard let path else { return }
        token = nil
        _ = run(path, ["auth", "logout"])
    }

    private static func run(_ path: String, _ args: [String]) -> (status: Int32, text: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env.removeValue(forKey: "ANTHROPIC_API_KEY")   // a stray key would override the sign-in
        env.removeValue(forKey: "ANTHROPIC_AUTH_TOKEN")
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return (-1, "") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self).trimmed)
    }
}

/// How Jarvis authenticates: your API key if you saved one, otherwise your `ant` sign-in.
enum Auth {
    static var available: Bool { Keychain.get() != nil || AntAuth.path != nil }

    static func header() async -> (field: String, value: String)? {
        if let key = Keychain.get() { return ("x-api-key", key) }
        if let t = await Task.detached(operation: { AntAuth.accessToken() }).value {
            return ("Authorization", "Bearer \(t)")
        }
        return nil
    }

    static let missing = "Add your Claude API key, or sign in with your Claude Console account, in \(Brand.name) → Settings."
}
