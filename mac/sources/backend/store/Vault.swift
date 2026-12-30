// The user's Mac password, kept in the Keychain so Jarvis can answer sudo prompts.
// Claude never sees it: the shell gets it through SUDO_ASKPASS, and it is scrubbed from any output.
// Using it needs one Touch ID (or password) unlock, which lasts an hour.
import Foundation
import LocalAuthentication
import Security

enum Vault {
    private static let service = "local.jarvis.mac-password"
    nonisolated(unsafe) static var unlockedUntil: Date?

    static var hasPassword: Bool { UserDefaults.standard.bool(forKey: "vaultSaved") }
    static var unlocked: Bool { (unlockedUntil ?? .distantPast) > Date() }

    // MARK: Keychain

    private static func read() -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    /// Checks the password with sudo first; returns an error message, or nil when saved.
    static func save(_ password: String) async -> String? {
        guard !password.isEmpty else { return "Type your Mac password first." }
        let ok = await verify(password)
        guard ok else { return "That password didn't work for sudo on this Mac." }
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = Data(password.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess else { return "The Keychain refused to save it." }
        UserDefaults.standard.set(true, forKey: "vaultSaved")
        return nil
    }

    static func remove() {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary)
        UserDefaults.standard.set(false, forKey: "vaultSaved")
        unlockedUntil = nil
    }

    static func lock() { unlockedUntil = nil }

    /// One Touch ID (or Mac password) check, then the password can be used for an hour.
    static func unlock(reason: String) async -> Bool {
        if unlocked { return true }
        let ctx = LAContext()
        ctx.localizedCancelTitle = "Not now"
        let ok = (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
        if ok { unlockedUntil = Date().addingTimeInterval(3600) }
        return ok
    }

    private static func verify(_ password: String) async -> Bool {
        await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
            p.arguments = ["-S", "-k", "-p", "", "-v"]
            let input = Pipe()
            p.standardInput = input
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return false }
            input.fileHandleForWriting.write(Data((password + "\n").utf8))
            try? input.fileHandleForWriting.close()
            p.waitUntilExit()
            return p.terminationStatus == 0
        }.value
    }

    // MARK: Running sudo commands

    private static var folder: URL {
        let f = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Jarvis/askpass", isDirectory: true)
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        return f
    }

    /// Every `sudo` in the command becomes `sudo -A`, answered by a one-time file that is deleted afterwards.
    static func runSudo(_ command: String, in dir: URL) async -> (status: Int32, output: String) {
        guard let pw = read() else { return (-1, "No saved Mac password. Save it in Settings → \(Brand.name) mode → Mac password.") }
        let fm = FileManager.default
        let script = folder.appendingPathComponent("askpass.sh")
        if !fm.fileExists(atPath: script.path) {
            try? "#!/bin/sh\ncat \"$JARVIS_ASKPASS_FILE\"\n".write(to: script, atomically: true, encoding: .utf8)
        }
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        let secret = folder.appendingPathComponent(UUID().uuidString)
        fm.createFile(atPath: secret.path, contents: Data((pw + "\n").utf8), attributes: [.posixPermissions: 0o600])
        defer { try? fm.removeItem(at: secret) }

        let rewritten = command.replacingOccurrences(of: #"(?<![\w-])sudo(?!\s+-A)(?=\s)"#, with: "sudo -A",
                                                     options: .regularExpression)
        var r = await Shell.run(rewritten, in: dir, env: ["SUDO_ASKPASS": script.path, "JARVIS_ASKPASS_FILE": secret.path])
        if r.output.contains(pw) { r.output = r.output.replacingOccurrences(of: pw, with: "••••••") }
        return r
    }
}
