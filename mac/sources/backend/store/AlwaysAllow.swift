// "Always allow": steps the user approved once for good, and the ones that can never be always-allowed.
import Foundation

struct AlwaysAllowEntry: Codable, Hashable {
    var key: String
    var label: String
    var added: Date
}

enum AlwaysAllow {
    /// The action key: tool name plus a normalized command or app identifier.
    static func key(_ tool: String, _ parts: String...) -> String {
        ([tool] + parts.map(normalize)).joined(separator: "|")
    }

    static func normalize(_ s: String) -> String {
        s.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private static let words = [
        "pay", "buy", "purchase", "order", "checkout", "transfer", "delete", "erase", "trash", "remove", "empty",
        "uninstall", "send", "post", "publish", "tweet", "submit", "reply", "share", "invite", "sudo",
    ]
    private static let commandTokens: Set<String> = ["rm", "rmdir", "srm", "shred", "kill", "killall", "pkill", "unlink"]

    /// Payments, deletes, sends or posts, git push, rm, kill and uninstall are never always-allowed,
    /// even if an entry for them exists.
    static func neverAllowed(_ text: String) -> Bool {
        let l = text.lowercased()
        if words.contains(where: { l.contains($0) }) { return true }
        let tokens = l.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }).map(String.init)
        if tokens.contains(where: { commandTokens.contains($0) }) { return true }
        if tokens.contains("git") && tokens.contains("push") { return true }
        return false
    }
}
