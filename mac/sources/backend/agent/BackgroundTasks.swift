// Background tasks: start with “&” in the bar. Up to 4 run at once; tasks that click and type in apps
// take turns through the app lane. Each task is its own conversation with its own approvals.
import AppKit
import Combine

/// One task at a time may control the mouse and keyboard.
@MainActor
final class AppLane {
    static let shared = AppLane()
    private(set) var isBusy = false
    var waiters: [(id: UUID, c: CheckedContinuation<Bool, Never>)] = []

    /// Waits for the lane. Returns false if the waiting task was stopped first, so Stop never hangs here.
    func acquire() async -> Bool {
        if Task.isCancelled { return false }
        if !isBusy { isBusy = true; return true }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { waiters.append((id, $0)) }
        } onCancel: {
            Task { @MainActor in AppLane.shared.giveUp(id) }
        }
    }

    private func giveUp(_ id: UUID) {
        if let i = waiters.firstIndex(where: { $0.id == id }) { waiters.remove(at: i).c.resume(returning: false) }
    }

    func release() {
        if waiters.isEmpty { isBusy = false } else { waiters.removeFirst().c.resume(returning: true) }
    }
}

@MainActor
final class BgTask: ObservableObject, Identifiable {
    let id = UUID()
    let prompt: String
    let session: ChatSession
    let created = Date()
    @Published var started = false
    @Published var finished: Date?

    init(prompt: String, session: ChatSession) {
        self.prompt = prompt
        self.session = session
    }

    var title: String { prompt.replacingOccurrences(of: "\n", with: " ").clipped(70) }
    var needsYou: Bool { session.items.contains { $0.role == .approval && $0.status == .pending } }
    var answer: String { session.items.last { $0.role == .assistant }?.text ?? "" }
    var status: String {
        if !started { return "Queued" }
        if needsYou { return "Needs you" }
        if finished == nil { return liveStep(session) }
        if session.items.last?.role == .error { return "Didn't finish" }
        return "Done"
    }
}

@MainActor
final class BackgroundTasks: ObservableObject {
    static let shared = BackgroundTasks()
    static let maxRunning = 4
    @Published var tasks: [BgTask] = []

    var active: Int { tasks.filter { $0.finished == nil }.count }

    func start(_ prompt: String, context: CapturedContext) {
        let text = prompt.trimmed
        guard !text.isEmpty else { return }
        let s = ChatSession()
        s.remote = true
        s.setContext(context)
        let task = BgTask(prompt: text, session: s)
        s.onNeedsApproval = { desc in
            Mac.notify("Task needs you: \(task.title)", desc.clipped(140))
            task.objectWillChange.send()
        }
        s.onFinish = { [weak self] in
            task.finished = Date()
            let a = task.answer
            Mac.notify(task.status == "Done" ? "Task done: \(task.title)" : "Task stopped: \(task.title)",
                       a.isEmpty ? "Open \(Brand.name) to see it." : a.clipped(160))
            Store.shared.record("🧵", "Background task finished: \(task.title)")
            PhoneServer.shared.recordCompletion(kind: "task", title: task.title,
                                                status: task.status == "Done" ? "done" : "stopped", summary: a)
            self?.pump()
        }
        tasks.insert(task, at: 0)
        if tasks.count > 20 { tasks = Array(tasks.prefix(20)) + tasks.dropFirst(20).filter { $0.finished == nil } }
        Store.shared.record("🧵", "Background task started: \(task.title)")
        pump()
    }

    private func pump() {
        let running = tasks.filter { $0.started && $0.finished == nil }.count
        guard running < Self.maxRunning else { return }
        for t in tasks.reversed() where !t.started {
            t.started = true
            t.session.send(t.prompt)
            if tasks.filter({ $0.started && $0.finished == nil }).count >= Self.maxRunning { break }
        }
        objectWillChange.send()
    }

    func stop(_ t: BgTask) {
        t.session.stop()
        if !t.started { t.started = true; t.finished = Date() }
        objectWillChange.send()
    }

    func remove(_ t: BgTask) {
        if t.finished == nil { t.session.stop() }
        tasks.removeAll { $0.id == t.id }
    }

    func clearFinished() { tasks.removeAll { $0.finished != nil } }
}

extension BgTask: Equatable {
    nonisolated static func == (a: BgTask, b: BgTask) -> Bool { a.id == b.id }
}

// MARK: - In the bar

/// What a running session is doing right now, in a few words.
@MainActor
func liveStep(_ s: ChatSession) -> String {
    guard let last = s.items.last(where: { $0.role != .user }) else { return "Starting…" }
    switch last.role {
    case .thinking:
        let t = last.text.replacingOccurrences(of: "\n", with: " ").trimmed
        return "Thinking: " + String(t.suffix(80))
    case .assistant: return "Writing: " + String(last.text.replacingOccurrences(of: "\n", with: " ").suffix(80))
    case .approval: return last.status == .pending ? "Waiting for you: \(last.text)" : last.text
    case .error: return "Problem: \(last.text)"
    default: return last.text
    }
}
