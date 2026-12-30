// Tools that change what Jarvis keeps: memory, rules and custom / commands, plus searching past chats.
import AppKit

@MainActor
extension ChatSession {
    /// remember, forget, update_memory, add_rule, update_rule, remove_rule, add_command, remove_command, search_history.
    func runMemoryTool(_ call: ToolCall) async throws -> [String: Any]? {
        let arg = call.arg, ok = call.ok, fail = call.fail, input = call.input
        switch call.name {
        case "remember":
            guard !arg("fact").isEmpty else { return fail("fact is empty") }
            let (m, added) = store.addMemory(arg("fact"))
            guard added else { return ok("Already saved as \(m.id).") }
            add(.activity, "🧠 Remembered: \(m.text)")
            return ok("Saved as \(m.id).")
        case "forget":
            guard let m = store.deleteMemory(arg("memory_id")) else { return fail("No memory with id \(arg("memory_id")).") }
            add(.activity, "🗑 Forgot: \(m.text)")
            return ok("Deleted \(m.id).")
        case "update_memory":
            let id = arg("memory_id"), text = arg("fact")
            guard store.memories.contains(where: { $0.id == id }) else { return fail("No memory with id \(id).") }
            guard !text.isEmpty else { return fail("fact is empty") }
            store.updateMemory(id, text: text)
            add(.activity, "🧠 Updated memory: \(text)")
            return ok("Updated \(id).")
        case "add_rule":
            guard !arg("rule").isEmpty else { return fail("rule is empty") }
            let (r, added) = store.addRule(arg("rule"))
            guard added else { return ok("Already saved as \(r.id).") }
            add(.activity, "📏 New rule: \(r.text)")
            return ok("Saved as \(r.id).")
        case "update_rule":
            let id = arg("rule_id"), text = arg("rule")
            guard store.rules.contains(where: { $0.id == id }) else { return fail("No rule with id \(id).") }
            guard !text.isEmpty else { return fail("rule is empty") }
            store.updateRule(id, text: text)
            add(.activity, "📏 Updated rule: \(text)")
            return ok("Updated \(id).")
        case "remove_rule":
            guard let r = store.deleteRule(arg("rule_id")) else { return fail("No rule with id \(arg("rule_id")).") }
            add(.activity, "🗑 Removed rule: \(r.text)")
            return ok("Deleted \(r.id).")
        case "add_command":
            let name = arg("name").lowercased()
                .replacingOccurrences(of: "/", with: "")
                .components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-")).inverted)
                .filter { !$0.isEmpty }.joined(separator: "-")
            let prompt = arg("prompt")
            guard !name.isEmpty, !prompt.isEmpty else { return fail("name and prompt are required.") }
            if commands.contains(where: { $0.name == name }) { return fail("/\(name) is a built-in command; pick another name.") }
            if let i = store.customCommands.firstIndex(where: { $0.name == name }) {
                store.customCommands[i].prompt = prompt
                add(.activity, "⌘ Updated command /\(name)")
            } else {
                store.customCommands.append(CustomCommand(name: name, prompt: prompt))
                add(.activity, "⌘ Added command /\(name)")
            }
            store.record("⌘", "Command /\(name) saved by \(Brand.name)")
            return ok("Saved. /\(name) now appears in the / menu.")
        case "remove_command":
            let name = arg("name").lowercased().replacingOccurrences(of: "/", with: "").trimmed
            guard let i = store.customCommands.firstIndex(where: { $0.name == name }) else { return fail("No custom command named /\(name).") }
            store.customCommands.remove(at: i)
            add(.activity, "⌘ Removed command /\(name)")
            store.record("⌘", "Removed command /\(name)")
            return ok("Removed.")
        case "search_history":
            let q = arg("query")
            let days = (input["days"] as? NSNumber)?.doubleValue
            let found = store.searchHistory(q, days: days)
            add(.activity, "🔎 Searched past conversations\(q.isEmpty ? "" : ": \(q)")")
            return ok(found)
        default:
            return nil
        }
    }
}
