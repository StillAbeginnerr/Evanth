// Memory and rules: adding, editing and deleting them, each change recorded in History.
import Foundation

@MainActor
extension Store {
    /// Adds a memory, or returns the existing one if the same text (ignoring case and spacing) is already saved.
    @discardableResult
    func addMemory(_ text: String) -> (item: MemoryItem, added: Bool) {
        if let same = memories.first(where: { $0.text.dedupKey == text.dedupKey }) { return (same, false) }
        let m = MemoryItem(id: nextID("m"), text: text, created: Date())
        memories.append(m)
        record("🧠", "Remembered: \(text)", undo: .deleteMemory(id: m.id))
        return (m, true)
    }

    @discardableResult
    func deleteMemory(_ id: String, log: Bool = true) -> MemoryItem? {
        guard let i = memories.firstIndex(where: { $0.id == id }) else { return nil }
        let m = memories.remove(at: i)
        if log { record("🗑", "Forgot: \(m.text)", undo: .restoreMemory(m)) }
        return m
    }

    func updateMemory(_ id: String, text: String) {
        guard !text.isEmpty, let i = memories.firstIndex(where: { $0.id == id }), memories[i].text != text else { return }
        let old = memories[i].text
        memories[i].text = text
        record("✏️", "Edited memory: \(text)", undo: .setMemoryText(id: id, text: old))
    }

    /// Adds a rule, or returns the existing one if the same text (ignoring case and spacing) is already saved.
    @discardableResult
    func addRule(_ text: String) -> (item: RuleItem, added: Bool) {
        if let same = rules.first(where: { $0.text.dedupKey == text.dedupKey }) { return (same, false) }
        let r = RuleItem(id: nextID("r"), text: text, enabled: true, created: Date())
        rules.append(r)
        record("📏", "Added rule: \(text)", undo: .deleteRule(id: r.id))
        return (r, true)
    }

    @discardableResult
    func deleteRule(_ id: String, log: Bool = true) -> RuleItem? {
        guard let i = rules.firstIndex(where: { $0.id == id }) else { return nil }
        let r = rules.remove(at: i)
        if log { record("🗑", "Removed rule: \(r.text)", undo: .restoreRule(r)) }
        return r
    }

    func updateRule(_ id: String, text: String) {
        guard !text.isEmpty, let i = rules.firstIndex(where: { $0.id == id }), rules[i].text != text else { return }
        let old = rules[i].text
        rules[i].text = text
        record("✏️", "Edited rule: \(text)", undo: .setRuleText(id: id, text: old))
    }

    func setRule(_ id: String, enabled: Bool) {
        if let i = rules.firstIndex(where: { $0.id == id }) { rules[i].enabled = enabled }
    }
}
