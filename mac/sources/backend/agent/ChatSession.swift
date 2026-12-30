// The agent: sends the conversation to Claude, streams replies, runs tools, asks for approval.
import AppKit

@MainActor
final class ChatSession: ObservableObject {
    enum Decision { case allow, allowHour, deny }

    /// Set when this session runs an automated routine instead of a conversation in the bar.
    let routine: Routine?
    var needsAttention = false
    func clearAttention() { needsAttention = false }

    init(routine: Routine? = nil) {
        self.routine = routine
    }

    /// Driven from the iPhone app or run as a background task: approvals don't pop up the Mac's bar.
    var remote = false
    var toolCallsThisRun = 0
    var planItemID: UUID?
    var onFinish: (() -> Void)?
    var onNeedsApproval: ((String) -> Void)?

    func showPanel() {
        if routine == nil && !remote { AppDelegate.shared.showPassive() }
    }

    @Published var items: [ChatItem] = []
    @Published var busy = false
    @Published var context = CapturedContext()
    @Published var attachScreen = false
    @Published var attachClipboard = false
    /// Photos uploaded from the iPhone for the next message; sent to Claude as images (it has no tool to open image files).
    var attachImages: [String] = []
    @Published var tick = 0

    let store = Store.shared
    let ui = UIElements()
    var apiMessages: [[String: Any]] = []
    private var task: Task<Void, Never>?
    var currentAssistant: UUID?
    var invalidInputs: Set<String> = []
    var waiters: [UUID: CheckedContinuation<Decision, Never>] = [:]
    var lastShot: Shot?
    private(set) var conversationID = UUID()
    // The system prompt and tools stay fixed for a whole conversation: Claude's reasoning is tied to them,
    // and changing them mid-conversation makes the API reject the next request.
    var frozenSystem: String?
    var frozenTools: [[String: Any]]?
    var sentMemoryAndRules = ""
    var containerID: String?       // code-execution container used by web search, kept per conversation
    var typedThisTask: [String] = []  // shown in the preview before a serious step
    var runAnswer = ""

    func add(_ role: ChatItem.Role, _ text: String) {
        if role == .error { store.logEvent("error", text, app: context.appName) }
        items.append(ChatItem(role: role, text: text))
        currentAssistant = nil
        tick += 1
    }

    func setContext(_ c: CapturedContext) {
        guard !busy else { return }  // don't switch the target app in the middle of a task
        var c = c
        if store.isBlocked(app: c.appName, title: c.windowTitle) { c.selection = nil }
        context = c
        attachScreen = false
        attachClipboard = false
    }

    /// Reopens a past chat: its messages come back on screen and as context for Claude.
    func resume(_ conversation: Conversation) {
        stop(silent: true)
        items = []
        apiMessages = []
        lastShot = nil
        frozenSystem = nil
        frozenTools = nil
        containerID = nil
        conversationID = conversation.id
        for t in conversation.turns {
            let role = t.role == "assistant" ? "assistant" : "user"
            guard !t.text.trimmed.isEmpty else { continue }
            // Keep the API's turn order valid: start with the user, merge repeats.
            if apiMessages.isEmpty && role == "assistant" { continue }
            if let last = apiMessages.last, last["role"] as? String == role, let prev = last["content"] as? String {
                apiMessages[apiMessages.count - 1]["content"] = prev + "\n\n" + t.text
            } else {
                apiMessages.append(["role": role, "content": t.text])
            }
            items.append(ChatItem(role: role == "user" ? .user : .assistant, text: t.text))
        }
        let last = conversation.turns.last?.date ?? conversation.started
        let when = Calendar.current.isDateInToday(last) ? last.formatted(date: .omitted, time: .shortened)
            : last.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        add(.activity, "Finished · last message \(when)")
    }

    func newChat() {
        stop(silent: true)
        items = []
        apiMessages = []
        lastShot = nil
        frozenSystem = nil
        frozenTools = nil
        conversationID = UUID()
        containerID = nil
        tick += 1
    }

    /// The run in progress. Stop ends it at once, even if its task is stuck in a call that ignores cancellation;
    /// the stuck task then finds a different token when it wakes, and leaves quietly.
    private var runToken: UUID?
    private var headlessDone: CheckedContinuation<Void, Never>?

    /// Clears the busy state for this run, once. Returns false if the run was already ended (by Stop).
    private func endRun(_ token: UUID) -> Bool {
        guard runToken == token else { return false }
        runToken = nil
        releaseAppLane()
        busy = false
        currentAssistant = nil
        headlessDone?.resume()
        headlessDone = nil
        return true
    }

    func stop(silent: Bool = false) {
        guard busy || !waiters.isEmpty else { return }
        task?.cancel()
        for (_, c) in waiters { c.resume(returning: .deny) }
        waiters = [:]
        for i in items.indices where items[i].role == .approval && items[i].status == .pending {
            items[i].status = .denied
        }
        if !silent { add(.activity, "⏹ Stopped.") }
        guard let token = runToken else { return }
        let headless = headlessDone != nil
        let partial = runAnswer.trimmed
        guard endRun(token) else { return }
        if !headless {   // runHeadless logs its own answer when it returns
            if !partial.isEmpty { store.logTurn(conversationID, role: "assistant", text: partial, app: context.appName) }
            onFinish?()
        }
    }

    func decide(_ id: UUID, _ d: Decision) {
        waiters.removeValue(forKey: id)?.resume(returning: d)
    }

    func send(_ question: String, display: String? = nil, screen: Bool? = nil) {
        guard !busy else { return }
        let q = question.trimmed
        guard !q.isEmpty else { return }
        let key = ""
        guard Auth.available else {
            add(.error, Auth.missing)
            AppDelegate.shared.openSettings(.settings)
            return
        }
        if store.monthCost > store.monthlyBudget {
            add(.activity, "Heads up: this month's spend (\(money(store.monthCost))) is over your \(money(store.monthlyBudget)) budget.")
        }
        add(.user, display ?? q)
        store.logEvent("ask", (display ?? q).clipped(140), app: context.appName)
        // "Morning briefing": answered locally as plain text, read-only, no Claude call.
        if Briefing.isRequest(q) {
            busy = true
            Task {
                let text = await Briefing.gather(ask: true).text
                self.add(.assistant, text)
                self.busy = false
                self.onFinish?()
            }
            return
        }
        let withScreen = screen ?? attachScreen
        let withClipboard = attachClipboard
        busy = true
        runAnswer = ""
        typedThisTask = []
        toolCallsThisRun = 0
        planItemID = nil
        let runStart = items.count
        let app = context.appName
        store.logTurn(conversationID, role: "user", text: q, app: app)
        let token = UUID()
        runToken = token
        task = Task {
            await self.converse(question: q, screen: withScreen, clipboard: withClipboard, key: key)
            let answer = self.runAnswer.trimmed
            guard self.endRun(token) else { return }   // Stop already ended this run
            if !answer.isEmpty {
                self.store.logTurn(self.conversationID, role: "assistant", text: answer, app: app)
            }
            self.onFinish?()
            self.reviewRun(question: q, answer: answer, from: runStart, app: app)
        }
    }

    /// After a task that used tools or hit trouble, check it met the objective and learn a lesson if not.
    private func reviewRun(question: String, answer: String, from start: Int, app: String) {
        let run = items.count > start ? Array(items[start...]) : []
        let log = run.filter { [.activity, .error, .approval].contains($0.role) }
            .map { ($0.role == .approval ? "[approval: \($0.status == .denied ? "denied" : "allowed")] " : $0.role == .error ? "[error] " : "") + $0.text }
        let troubled = run.contains { $0.role == .error || ($0.role == .approval && $0.status == .denied) }
        guard Evolve.on, toolCallsThisRun >= 2 || troubled else { return }
        let calls = toolCallsThisRun
        Task { @MainActor in
            guard let r = await Evolve.review(question: question, answer: answer, log: log, toolCalls: calls, app: app) else { return }
            guard !self.busy else { return }   // a new task started; the lesson is saved anyway
            if !r.lesson.isEmpty {
                self.add(.activity, (r.met == "yes" ? "🎓 Faster next time: " : "🎓 Next time: ") + r.lesson)
            } else if r.met != "yes" {
                self.add(.activity, "🎓 Not fully done: \(r.why)")
            }
        }
    }

    /// Runs a routine's instruction to the end without the bar. Returns the final answer and the activity log.
    func runHeadless(_ prompt: String) async -> (String, [String]) {
        let key = ""
        guard Auth.available else { return (Auth.missing, []) }
        busy = true
        runAnswer = ""
        typedThisTask = []
        add(.user, prompt)
        store.logTurn(conversationID, role: "user", text: "[Routine: \(routine?.name ?? "")] \(prompt)", app: context.appName)
        // Run in its own task so Stop can return control to the caller (a routine or the iPhone)
        // even if the run is stuck somewhere that ignores cancellation.
        let token = UUID()
        runToken = token
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            headlessDone = done
            task = Task {
                await self.converse(question: prompt, screen: false, clipboard: false, key: key)
                _ = self.endRun(token)
            }
        }
        let answer = runAnswer.trimmed
        if !answer.isEmpty { store.logTurn(conversationID, role: "assistant", text: answer, app: context.appName) }
        let log = items.filter { $0.role == .activity || $0.role == .error }.map(\.text)
        return (answer, log)
    }

    static let stoppedNote = "The command was stopped (or timed out); it did not fail. Don't retry unless the user asks.\n"

    /// Live thinking, shown as a collapsible "Thinking" row above the answer.
    var currentThinking: UUID?

    /// Ask for readable (summarized) thinking so it can be shown. If the API doesn't accept it, fall back once.
    static var thinkingDisplayOK = true

    /// Only one task at a time may move the mouse and type. Wait for the screen, then bring the app forward.
    var holdingLane = false
}
