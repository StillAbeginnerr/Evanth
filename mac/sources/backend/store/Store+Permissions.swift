// What Jarvis may do and how: "Always allow" entries, blocked apps and words, and writing style per app.
import Foundation

@MainActor
extension Store {
    func isAlwaysAllowed(_ key: String) -> Bool {
        !AlwaysAllow.neverAllowed(key) && alwaysAllowed.contains { $0.key == key }
    }

    @discardableResult
    func addAlwaysAllowed(key: String, label: String) -> Bool {
        guard !key.isEmpty, !AlwaysAllow.neverAllowed(key + " " + label) else { return false }
        if !alwaysAllowed.contains(where: { $0.key == key }) {
            alwaysAllowed.append(AlwaysAllowEntry(key: key, label: label.clipped(160), added: Date()))
        }
        return true
    }

    func revokeAlwaysAllowed(_ key: String) {
        alwaysAllowed.removeAll { $0.key == key }
    }

    /// Jarvis never reads or acts in a blocked app, or in a window whose title has a blocked word.
    func isBlocked(app: String, title: String?) -> Bool {
        let a = app.lowercased()
        if blockedApps.contains(where: { !$0.trimmed.isEmpty && a == $0.trimmed.lowercased() }) { return true }
        let t = (title ?? "").lowercased()
        return blockedWords.contains { !$0.trimmed.isEmpty && t.contains($0.trimmed.lowercased()) }
    }

    /// Writing style for the app you're in: your own setting first, then a sensible default.
    func appStyle(app: String, title: String?) -> String? {
        let a = app.lowercased()
        let t = (title ?? "").lowercased()
        if let mine = appStyles.first(where: { !$0.app.trimmed.isEmpty && (a.contains($0.app.trimmed.lowercased()) || t.contains($0.app.trimmed.lowercased())) }) {
            return mine.instruction
        }
        func any(_ words: [String], in s: String) -> Bool { words.contains { s.contains($0) } }
        if any(["x.com", "twitter"], in: t) { return "X post: under 280 characters, punchy, no hashtags unless asked." }
        if t.contains("linkedin") { return "LinkedIn: professional and warm, short paragraphs, at most two hashtags." }
        if any(["mail", "outlook", "spark", "airmail", "superhuman"], in: a) || any(["gmail", "inbox", "outlook"], in: t) {
            return "Email: complete and polite, well structured, plain text (no Markdown), greeting and sign-off when replying."
        }
        if any(["slack", "messages", "whatsapp", "discord", "telegram", "teams", "signal"], in: a) || any(["whatsapp", "slack"], in: t) {
            return "Chat: short and casual, one or two sentences, no greeting or sign-off, plain text."
        }
        if any(["cursor", "xcode", "code", "terminal", "iterm", "warp", "zed", "intellij", "pycharm", "webstorm"], in: a) {
            return "Code: precise and technical, code in fenced blocks, commands exactly as typed."
        }
        if any(["notes", "pages", "word", "notion", "obsidian", "bear"], in: a) || t.contains("docs") {
            return "Document: clear prose, headings or bullet points where useful."
        }
        return nil
    }
}
