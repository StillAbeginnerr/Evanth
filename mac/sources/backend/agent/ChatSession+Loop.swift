// The agent loop: send the conversation to Claude, run the tools it asks for, and repeat until it answers.
import AppKit

@MainActor
extension ChatSession {
    func converse(question: String, screen: Bool, clipboard: Bool, key: String) async {
        var content: [[String: Any]] = []
        if screen && store.isBlocked(app: context.appName, title: context.windowTitle) {
            add(.error, "\(context.appName) is blocked in Settings → Apps, so \(Brand.name) didn't look at the screen.")
        } else if screen {
            let app = context.app
            do {
                let shot = try await background { try Mac.screenshot(of: app) }
                lastShot = shot
                content.append(imageBlock(shot))
                store.record("📷", "Looked at the screen (\(context.appName))")
            } catch {
                add(.error, error.localizedDescription)
            }
        }
        for path in attachImages {
            let ext = (path as NSString).pathExtension.lowercased()
            let type = ["jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "gif": "image/gif", "webp": "image/webp"][ext]
            guard let type, let data = FileManager.default.contents(atPath: path), data.count <= 5_000_000 else { continue }
            content.append(["type": "image", "source": ["type": "base64", "media_type": type, "data": data.base64EncodedString()]])
        }
        attachImages = []
        content.append(["type": "text", "text": contextText(clipboard: clipboard) + question])
        context.selection = nil
        attachScreen = false
        attachClipboard = false
        apiMessages.append(["role": "user", "content": content])
        let current = memoryAndRules()
        if frozenSystem != nil && current != sentMemoryAndRules {
            apiMessages.append(["role": "system", "content": "Memory and rules have changed since this conversation started. This replaces the earlier version:\n\n" + current])
            sentMemoryAndRules = current
        }

        var step = 0
        var recentCalls: [String] = []
        while true {
            if Task.isCancelled { return }
            step += 1
            if step > 1 && (step - 1) % 200 == 0 {
                guard await checkpoint(steps: step - 1) else {
                    add(.activity, "Paused after \(step - 1) steps. Say \"continue\" to pick it up again.")
                    return
                }
            }
            compactHistory()
            let turn: Turn
            do {
                turn = try await streamOnce(key: key)
            } catch {
                if !Task.isCancelled { add(.error, describe(error)) }
                return
            }
            store.recordUsage(input: turn.input, output: turn.output, cacheRead: turn.cacheRead,
                              cacheWrite: turn.cacheWrite, searches: turn.searches)
            let hasToolUse = turn.blocks.contains { $0["type"] as? String == "tool_use" }
            switch turn.stopReason {
            case "tool_use":
                apiMessages.append(["role": "assistant", "content": turn.blocks])
                var results: [[String: Any]] = []
                for b in turn.blocks where b["type"] as? String == "tool_use" {
                    toolCallsThisRun += 1
                    let sig = (b["name"] as? String ?? "") + ((try? JSONSerialization.data(withJSONObject: b["input"] ?? [:], options: .sortedKeys))
                        .map { String(decoding: $0, as: UTF8.self) } ?? "")
                    recentCalls.append(sig)
                    if recentCalls.count > 6 { recentCalls.removeFirst() }
                    results.append(await execute(b))
                }
                apiMessages.append(["role": "user", "content": results])
                // The same action five times in a row means it's stuck: stop rather than burn steps.
                if recentCalls.count >= 5, Set(recentCalls.suffix(5)).count == 1,
                   !(recentCalls.last ?? "").hasPrefix("update_plan") {
                    add(.error, "Stopped: \(Brand.name) repeated the same step five times without progress. Try rephrasing, or say \"continue\" with a hint.")
                    return
                }
            case "pause_turn":
                // Web search paused mid-turn: send the turn back unchanged and the server resumes.
                apiMessages.append(["role": "assistant", "content": turn.blocks])
            case "refusal":
                add(.error, "Claude declined this request.")
                return
            case "max_tokens":
                if !hasToolUse { apiMessages.append(["role": "assistant", "content": turn.blocks]) }
                add(.error, "The answer was cut off at the length limit.")
                return
            default:
                apiMessages.append(["role": "assistant", "content": turn.blocks])
                return
            }
        }
    }

    /// Every 200 steps: show progress and ask whether to keep going. Routines and iPhone requests pause instead.
    private func checkpoint(steps: Int) async -> Bool {
        if routine != nil || remote { needsAttention = true; return false }
        var item = ChatItem(role: .approval, text: "\(steps) steps done. Keep going?")
        item.risky = false
        item.canGrant = false
        items.append(item)
        currentAssistant = nil
        tick += 1
        showPanel()
        NSSound(named: "Tink")?.play()
        onNeedsApproval?("Checkpoint after \(steps) steps")
        let d: Decision = await withCheckedContinuation { c in waiters[item.id] = c }
        if let i = items.firstIndex(where: { $0.id == item.id }) { items[i].status = d == .deny ? .denied : .allowed }
        return d != .deny
    }

    /// Long runs: shorten old screenshots and tool output so a task can go on for thousands of steps.
    private func compactHistory() {
        let keep = 14
        guard apiMessages.count > keep + 6 else { return }
        func shrink(_ block: [String: Any]) -> [String: Any] {
            var b = block
            switch b["type"] as? String {
            case "image":
                return ["type": "text", "text": "[older screenshot removed to save space]"]
            case "text":
                if let t = b["text"] as? String, t.count > 1500 { b["text"] = String(t.prefix(600)) + "\n[…shortened]" }
            case "tool_result":
                if let t = b["content"] as? String, t.count > 1500 {
                    b["content"] = String(t.prefix(600)) + "\n[…older output shortened]"
                } else if let arr = b["content"] as? [[String: Any]] {
                    b["content"] = arr.map(shrink)
                }
            default: break
            }
            return b
        }
        for i in 0..<(apiMessages.count - keep) where apiMessages[i]["role"] as? String == "user" {
            if let arr = apiMessages[i]["content"] as? [[String: Any]] { apiMessages[i]["content"] = arr.map(shrink) }
        }
    }

    private func contextText(clipboard: Bool) -> String {
        func limit(_ s: String) -> String {
            s.count > 100_000 ? String(s.prefix(100_000)) + "\n[truncated: longer than 100,000 characters]" : s
        }
        var s = "<context>\nApp: \(context.appName)"
        if let t = context.windowTitle, !t.isEmpty { s += " — \(t)" }
        if let style = store.appStyle(app: context.appName, title: context.windowTitle) { s += "\nApp style: \(style)" }
        s += "\nTime: \(Date().formatted(date: .complete, time: .shortened))"
        if let sel = context.selection { s += "\nSelected text:\n<<<\n\(limit(sel))\n>>>" }
        if clipboard, let c = Mac.clipboardText() { s += "\nClipboard:\n<<<\n\(limit(c))\n>>>" }
        return s + "\n</context>\n\n"
    }

    /// The activity line for a command that didn't finish with exit code 0.
    static func commandEndLine(_ status: Int32, _ command: String) -> String {
        switch status {
        case -2: return "Timed out `\(command.clipped(60))`"
        case -3: return "Stopped `\(command.clipped(60))`"
        default: return "Exit code \(status) from `\(command.clipped(60))`"
        }
    }

    func imageBlock(_ shot: Shot) -> [String: Any] {
        ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": shot.base64]]
    }

    func background<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await Task.detached(priority: .userInitiated) { try work() }.value
    }

    private func describe(_ error: Error) -> String {
        if let e = error as? URLError { return "Can't reach Claude: \(e.localizedDescription)" }
        return error.localizedDescription
    }
}
