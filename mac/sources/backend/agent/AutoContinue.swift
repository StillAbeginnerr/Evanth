// Auto-continue: when Claude Code stops at its usage limit, save the task and pick the chat up again after the reset.
import AppKit

/// A chat waiting for Claude Code's limit to reset. Saved in auto-continue.json.
struct PendingContinue: Codable, Identifiable {
    var id = UUID()
    let chatID: UUID       // the conversation to continue
    let request: String    // the user's original request in that chat
    var resetAt: Date?     // from Claude Code's message, when it showed one
    var nextTry: Date
}

@MainActor
final class AutoContinue {
    static let shared = AutoContinue()
    static let message = "Continue where you left off"
    static let retry: TimeInterval = 5 * 60
    private(set) var pending: [PendingContinue] = []
    private var timer: Timer?
    private var checking = false
    private var file: URL { Store.shared.dir.appendingPathComponent("auto-continue.json") }

    func start() {
        guard timer == nil else { return }
        if let data = try? Data(contentsOf: file) {
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            pending = (try? dec.decode([PendingContinue].self, from: data)) ?? []
        }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            Task { @MainActor in await AutoContinue.shared.tick() }
        }
    }

    /// Saves the session's task to continue later. Nil when the chat has no request of the user's to continue.
    func pause(_ s: ChatSession, resetAt: Date?) -> PendingContinue? {
        start()
        let turns = Store.shared.conversations.first { $0.id == s.conversationID }?.turns ?? []
        let logged: [String] = turns.filter { $0.role == "user" }.map(\.text)
        let shown: [String] = s.items.filter { $0.role == .user }.map(\.text)
        let asked = logged + shown
        guard let request = asked.last(where: { $0 != Self.message && !$0.trimmed.isEmpty })
            ?? pending.first(where: { $0.chatID == s.conversationID })?.request else { return nil }
        let wait = resetAt.map { max($0, Date()).addingTimeInterval(30) } ?? Date().addingTimeInterval(Self.retry)
        let p = PendingContinue(chatID: s.conversationID, request: request, resetAt: resetAt, nextTry: wait)
        pending.removeAll { $0.chatID == s.conversationID }
        pending.append(p)
        save()
        Store.shared.record("⏸", "Claude Code hit its limit; will continue: \(request.clipped(80))")
        return p
    }

    static func statusLine(_ p: PendingContinue) -> String {
        guard let r = p.resetAt else { return "Paused for Claude Code's limit, will try again every few minutes" }
        let time = Calendar.current.isDateInToday(r) ? r.formatted(date: .omitted, time: .shortened)
            : r.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        return "Paused until \(time), will continue automatically"
    }

    func cancel(_ id: UUID) {
        guard pending.contains(where: { $0.id == id }) else { return }
        pending.removeAll { $0.id == id }
        save()
        mark(id, "Auto-continue cancelled")
        Store.shared.record("⏹", "Cancelled an auto-continue")
    }

    // MARK: Resuming

    private func tick() async {
        guard !checking, let p = pending.first(where: { $0.nextTry <= Date() }) else { return }
        checking = true
        defer { checking = false }
        // Only resume once Claude Code answers again.
        let probe = await ClaudeCodeCLI.run(prompt: "Reply with the single word: ready", in: URL(fileURLWithPath: NSHomeDirectory()),
                                            allowedTools: "Read", budget: 1)
        guard let i = pending.firstIndex(where: { $0.id == p.id }) else { return }   // cancelled meanwhile
        guard probe.ok else {
            let later = ClaudeLimit.isLimit(probe.text) ? ClaudeLimit.resetTime(in: probe.text) : nil
            pending[i].nextTry = later.map { max($0, Date()).addingTimeInterval(30) } ?? Date().addingTimeInterval(Self.retry)
            save()
            return
        }
        resume(p)
    }

    private func resume(_ p: PendingContinue) {
        guard let s = liveSession(p.chatID) ?? reopen(p.chatID) else { drop(p.id); return }
        let turns = Store.shared.conversations.first { $0.id == p.chatID }?.turns ?? []
        let inChat = s.items.contains { $0.role == .user && $0.text == p.request }
            || turns.contains { $0.role == "user" && $0.text == p.request }
        guard inChat else { drop(p.id); return }   // never resume without the user's own request in the chat
        if s.busy {
            if let i = pending.firstIndex(where: { $0.id == p.id }) { pending[i].nextTry = Date().addingTimeInterval(60) }
            save()
            return
        }
        drop(p.id)
        mark(p.id, "✓ Claude Code is back, continuing")
        s.send(Self.message)
        Mac.notify("Continuing your task", p.request.clipped(140))
        Store.shared.record("▶️", "Continued after Claude Code's limit: \(p.request.clipped(80))")
    }

    /// The open session showing this chat: the bar, an iPhone chat or a background task.
    private func liveSession(_ chatID: UUID) -> ChatSession? {
        let all = [AppDelegate.shared.session] + Array(PhoneServer.shared.remoteSessions.values)
            + BackgroundTasks.shared.tasks.map(\.session)
        return all.first { $0.conversationID == chatID }
    }

    /// After a restart: reopen the saved chat as an iPhone chat, so it shows in Past chats and Tasks.
    private func reopen(_ chatID: UUID) -> ChatSession? {
        guard let conv = Store.shared.conversations.first(where: { $0.id == chatID }) else { return nil }
        let (_, s) = PhoneServer.shared.newSession()
        s.resume(conv)
        return s
    }

    private func drop(_ id: UUID) {
        pending.removeAll { $0.id == id }
        save()
    }

    /// Updates the chat's "Paused until…" line and removes its Cancel button.
    private func mark(_ id: UUID, _ text: String) {
        let all = [AppDelegate.shared.session] + Array(PhoneServer.shared.remoteSessions.values)
            + BackgroundTasks.shared.tasks.map(\.session)
        for s in all {
            for i in s.items.indices where s.items[i].autoContinueID == id {
                s.items[i].text = text
                s.items[i].autoContinueID = nil
                s.tick += 1
            }
        }
    }

    private func save() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = .prettyPrinted
        if let data = try? enc.encode(pending) { try? data.write(to: file, options: .atomic) }
    }
}
