// Running one tool call: checks that apply to every tool, then hands it to the group that owns it.
import AppKit

/// One tool call from Claude: its id, name and input, and the two ways to answer it.
struct ToolCall {
    static let denied = "The user denied this action. Stop and ask them what they'd like instead."
    let id: String
    let name: String
    let input: [String: Any]

    init(_ block: [String: Any]) {
        id = block["id"] as? String ?? ""
        name = block["name"] as? String ?? ""
        input = block["input"] as? [String: Any] ?? [:]
    }

    /// A text input, trimmed; empty when missing.
    func arg(_ key: String) -> String { (input[key] as? String)?.trimmed ?? "" }
    func ok(_ content: Any) -> [String: Any] { ["type": "tool_result", "tool_use_id": id, "content": content] }
    func fail(_ message: String) -> [String: Any] {
        ["type": "tool_result", "tool_use_id": id, "content": message, "is_error": true]
    }
}

@MainActor
extension ChatSession {
    /// Tools that read or act in the target app; blocked apps can't be touched by any of them.
    private static let touchesApp: Set<String> = ["read_window", "look_at_screen", "click", "set_text", "type_text", "press_keys", "click_at"]

    func execute(_ block: [String: Any]) async -> [String: Any] {
        let call = ToolCall(block)
        if Task.isCancelled { return call.fail("The user stopped the task.") }
        if invalidInputs.contains(call.id) { return call.fail("INVALID_JSON: the tool input wasn't valid JSON. Try again.") }
        let appName = context.appName
        if Self.touchesApp.contains(call.name) && store.isBlocked(app: appName, title: context.windowTitle) {
            return call.fail("\(appName) is blocked by the user in Settings → Apps. \(Brand.name) can't read or act in it.")
        }
        if call.name == "open_app" && store.isBlocked(app: call.arg("name"), title: nil) {
            return call.fail("\(call.arg("name")) is blocked by the user in Settings → Apps.")
        }

        do {
            if let result = try await runAppTool(call) { return result }
            if let result = try await runMemoryTool(call) { return result }
            if let result = try await runShellTool(call) { return result }
            if let result = try await runDayTool(call) { return result }
            return call.fail("Unknown tool \(call.name).")
        } catch {
            releaseAppLane()
            showPanel()
            store.logEvent("tool_error", "\(call.name): \(error.localizedDescription)", app: appName)
            add(.error, error.localizedDescription)
            return call.fail(error.localizedDescription)
        }
    }
}
