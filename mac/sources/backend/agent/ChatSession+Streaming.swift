// Streaming one turn from the Claude API: thinking, text, tool calls and web-search sources as they arrive.
import AppKit

@MainActor
extension ChatSession {
    struct Turn {
        var blocks: [[String: Any]] = []
        var stopReason = "end_turn"
        var input = 0, output = 0, cacheRead = 0, cacheWrite = 0, searches = 0
    }

    private func appendThinking(_ t: String) {
        guard !t.isEmpty else { return }
        if let id = currentThinking, let i = items.firstIndex(where: { $0.id == id }) {
            items[i].text += t
        } else {
            let item = ChatItem(role: .thinking, text: t)
            items.append(item)
            currentThinking = item.id
        }
        tick += 1
    }

    private func appendText(_ t: String) {
        runAnswer += t
        if let id = currentAssistant, let i = items.firstIndex(where: { $0.id == id }) {
            items[i].text += t
        } else {
            let item = ChatItem(role: .assistant, text: t)
            items.append(item)
            currentAssistant = item.id
        }
        tick += 1
    }

    static var thinkingConfig: [String: Any] {
        var t: [String: Any] = ["type": "adaptive", "block_binding": ["prefix_mismatch_behavior": "drop_block"]]
        if thinkingDisplayOK { t["display"] = "summarized" }
        return t
    }

    /// The blocks and counts gathered while one streamed reply comes in.
    struct StreamState {
        var turn = Turn()
        var blocks: [Int: [String: Any]] = [:]
        var partial: [Int: String] = [:]   // tool inputs, as JSON text still arriving
    }

    /// Sends the conversation and streams Claude's reply: thinking, text, tool calls and web-search sources.
    func streamOnce(key: String) async throws -> Turn {
        let req = try await makeRequest()
        let (bytes, resp) = try await URLSession.shared.bytes(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            let msg = try await Self.errorMessage(bytes)
            if http.statusCode == 400, Self.thinkingDisplayOK, (msg ?? "").contains("display") {
                Self.thinkingDisplayOK = false
                return try await streamOnce(key: key)
            }
            throw Self.apiError(http.statusCode, msg)
        }

        var state = StreamState()
        currentAssistant = nil
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let d = json.data(using: .utf8),
                  let ev = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
                  let type = ev["type"] as? String else { continue }
            try handle(type, ev, &state)
        }
        state.turn.blocks = state.blocks.keys.sorted().compactMap { state.blocks[$0] }
        return state.turn
    }

    /// The API request: headers, and a body whose system prompt and tools stay fixed for the whole conversation.
    private func makeRequest() async throws -> URLRequest {
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        guard let auth = await Auth.header() else { throw JarvisError(Auth.missing) }
        req.setValue(auth.value, forHTTPHeaderField: auth.field)
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        req.setValue("thinking-binding-controls-2026-08-01", forHTTPHeaderField: "anthropic-beta")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        if frozenSystem == nil {
            frozenSystem = systemPrompt()
            sentMemoryAndRules = memoryAndRules()
            frozenTools = nil
        }
        var body: [String: Any] = [
            "model": modelID,
            "max_tokens": 16000,
            "stream": true,
            "system": frozenSystem ?? systemPrompt(),
            "messages": apiMessages,
            "tools": requestTools(),
            "output_config": ["effort": "medium"],
            "thinking": Self.thinkingConfig,
            "cache_control": ["type": "ephemeral"],
        ]
        if let containerID { body["container"] = containerID }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    /// The tools for this conversation: routines that don't use apps get no app tools; web search when it's on.
    private func requestTools() -> [[String: Any]] {
        if let frozenTools { return frozenTools }
        var tools = Self.tools
        if let r = routine, !r.usesApps {
            let keep: Set<String> = ["remember", "forget", "add_rule", "remove_rule", "update_rule", "update_memory", "search_history", "notify_user", "save_lead",
                                     "add_reminder", "list_reminders", "complete_reminder", "add_event", "list_events"]
            tools = tools.filter { keep.contains($0["name"] as? String ?? "") }
        }
        if store.webSearchOn { tools.append(["type": "web_search_20260318", "name": "web_search", "max_uses": 5]) }
        frozenTools = tools
        return tools
    }

    /// The error message from a failed response body, if it has one.
    private static func errorMessage(_ bytes: URLSession.AsyncBytes) async throws -> String? {
        var data = Data()
        for try await b in bytes { data.append(b) }
        return ((try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? [String: Any])?["message"] as? String
    }

    /// A plain-English error for a failed API call.
    private static func apiError(_ status: Int, _ msg: String?) -> JarvisError {
        switch status {
        case 401: return JarvisError("Your API key was rejected. Check it in Settings.")
        case 429: return JarvisError("Rate limited. Try again in a moment.")
        case 529: return JarvisError("Claude is overloaded right now. Try again in a moment.")
        default: return JarvisError("Claude API error \(status): \(msg ?? "unknown error")" + ([400, 404].contains(status) ? customModelHint : ""))
        }
    }

    /// Applies one streamed event.
    private func handle(_ type: String, _ ev: [String: Any], _ state: inout StreamState) throws {
        let idx = ev["index"] as? Int ?? 0
        switch type {
        case "message_start":
            if let c = ((ev["message"] as? [String: Any])?["container"] as? [String: Any])?["id"] as? String { containerID = c }
            if let u = (ev["message"] as? [String: Any])?["usage"] as? [String: Any] {
                state.turn.input = u["input_tokens"] as? Int ?? 0
                state.turn.cacheRead = u["cache_read_input_tokens"] as? Int ?? 0
                state.turn.cacheWrite = u["cache_creation_input_tokens"] as? Int ?? 0
            }
        case "content_block_start":
            blockStarted(idx, ev, &state)
        case "content_block_delta":
            blockDelta(idx, ev, &state)
        case "content_block_stop":
            blockStopped(idx, &state)
        case "message_delta":
            if let s = (ev["delta"] as? [String: Any])?["stop_reason"] as? String { state.turn.stopReason = s }
            if let out = (ev["usage"] as? [String: Any])?["output_tokens"] as? Int { state.turn.output = out }
            if let n = ((ev["usage"] as? [String: Any])?["server_tool_use"] as? [String: Any])?["web_search_requests"] as? Int {
                state.turn.searches = n
            }
            if let c = ((ev["delta"] as? [String: Any])?["container"] as? [String: Any])?["id"] as? String { containerID = c }
        case "error":
            let msg = (ev["error"] as? [String: Any])?["message"] as? String ?? "stream error"
            throw JarvisError("Claude API error: \(msg)")
        default:
            break
        }
    }

    private func blockStarted(_ idx: Int, _ ev: [String: Any], _ state: inout StreamState) {
        guard var b = ev["content_block"] as? [String: Any] else { return }
        let bt = b["type"] as? String ?? ""
        if bt == "tool_use" || bt == "server_tool_use" { state.partial[idx] = "" }
        if bt == "thinking" { currentThinking = nil }
        if bt == "web_search_tool_result" { showSources(b["content"]) }
        if b["type"] as? String == "text", let t = b["text"] as? String, !t.isEmpty { appendText(t) }
        b["index"] = nil
        state.blocks[idx] = b
    }

    private func blockDelta(_ idx: Int, _ ev: [String: Any], _ state: inout StreamState) {
        guard var b = state.blocks[idx], let delta = ev["delta"] as? [String: Any] else { return }
        switch delta["type"] as? String {
        case "text_delta":
            let t = delta["text"] as? String ?? ""
            b["text"] = (b["text"] as? String ?? "") + t
            appendText(t)
        case "thinking_delta":
            let t = delta["thinking"] as? String ?? ""
            b["thinking"] = (b["thinking"] as? String ?? "") + t
            appendThinking(t)
        case "signature_delta":
            b["signature"] = delta["signature"]
        case "input_json_delta":
            state.partial[idx, default: ""] += delta["partial_json"] as? String ?? ""
        default:
            break
        }
        state.blocks[idx] = b
    }

    /// A tool call is complete: parse its input (marking bad JSON so the tool can say so) and show web searches.
    private func blockStopped(_ idx: Int, _ state: inout StreamState) {
        guard var b = state.blocks[idx], let bt = b["type"] as? String, bt == "tool_use" || bt == "server_tool_use" else { return }
        let raw = (state.partial[idx] ?? "").trimmed
        if raw.isEmpty {
            b["input"] = [String: Any]()
        } else if let obj = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any] {
            b["input"] = obj
        } else {
            b["input"] = [String: Any]()
            if bt == "tool_use", let id = b["id"] as? String { invalidInputs.insert(id) }
        }
        if bt == "server_tool_use", b["name"] as? String == "web_search" {
            let q = (b["input"] as? [String: Any])?["query"] as? String ?? ""
            add(.activity, "🌐 Searching the web\(q.isEmpty ? "" : ": \(q)")")
        }
        state.blocks[idx] = b
    }

    /// Lists the first few web results as an activity line.
    private func showSources(_ content: Any?) {
        guard let results = content as? [[String: Any]] else { return }  // an error comes back as an object
        let hosts = results.compactMap { ($0["url"] as? String).flatMap { URL(string: $0)?.host } }
        var seen = Set<String>()
        let unique = hosts.filter { seen.insert($0).inserted }.prefix(4)
        if !unique.isEmpty { add(.activity, "Sources: " + unique.joined(separator: ", ")) }
    }
}
