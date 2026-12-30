// Routines: tasks Jarvis repeats on a schedule — gathering info, watching an inbox,
// or acting as your secretary in a chat app. Results land in Settings → Routines and as notifications.
import AppKit
import Combine

struct Routine: Codable, Identifiable, Equatable {
    enum Repeat: String, Codable, CaseIterable {
        case minutes = "Every few minutes", daily = "Every day", weekdays = "Weekdays only"
    }

    var id = UUID()
    var name: String
    var instruction: String
    var repeatKind: Repeat = .daily
    var everyMinutes = 60
    var hour = 9
    var minute = 0
    var usesApps = false   // may click and type in apps (runs only while you're away)
    var secretary = false  // may send messages without asking (never money or deleting)
    var enabled = true
    var lastRun: Date?
    var nextRun: Date?

    var scheduleText: String {
        let t = String(format: "%02d:%02d", hour, minute)
        switch repeatKind {
        case .minutes: return everyMinutes >= 60 && everyMinutes % 60 == 0 ? "Every \(everyMinutes / 60) h" : "Every \(everyMinutes) min"
        case .daily: return "Every day at \(t)"
        case .weekdays: return "Weekdays at \(t)"
        }
    }

    func next(after d: Date) -> Date {
        switch repeatKind {
        case .minutes:
            return d.addingTimeInterval(Double(max(5, everyMinutes)) * 60)
        case .daily, .weekdays:
            let cal = Calendar.current
            var comps = DateComponents()
            comps.hour = hour
            comps.minute = minute
            var next = cal.nextDate(after: d, matching: comps, matchingPolicy: .nextTime) ?? d.addingTimeInterval(86400)
            while repeatKind == .weekdays && cal.isDateInWeekend(next) {
                next = cal.nextDate(after: next, matching: comps, matchingPolicy: .nextTime) ?? next.addingTimeInterval(86400)
            }
            return next
        }
    }

    static let templates: [Routine] = [
        Routine(name: "Morning news brief",
                instruction: "Search the web for today's most important news about AI agents, LLM pricing and AI agent platforms. Give me 5 short bullets with the source for each. If something big happened that affects my product, notify me.",
                repeatKind: .daily, hour: 9, minute: 0),
        Routine(name: "Competitor watch",
                instruction: "Search the web for anything new from AI agent platforms competing with my product: launches, pricing changes, funding. Summarize what changed in a few bullets with sources. Say 'nothing new' if there's nothing.",
                repeatKind: .weekdays, hour: 10, minute: 0),
        Routine(name: "Lead finder",
                instruction: "Find up to 10 new early users for my product who match the lead profile. Search the public web (Reddit, X, Hacker News, Product Hunt comments, forums and blogs) for recent posts where people describe the problem in their own words. Save each good one with save_lead, with a personal draft reply. Then report how many you saved and the best three.",
                repeatKind: .weekdays, hour: 10, minute: 0),
        Routine(name: "Inbox watch",
                instruction: "Open Gmail in Chrome. Look at unread emails in the inbox. For each one from a real person (investors, customers, partners), notify me with the sender and a one-line summary. Don't reply, archive or delete anything.",
                repeatKind: .minutes, everyMinutes: 30, usesApps: true),
        Routine(name: "WhatsApp secretary",
                instruction: "Open WhatsApp. Check for unread messages from [NAME]. Reply on my behalf, friendly and brief: I'm busy right now and will reply properly by 6pm. If they ask about money, prices, deals, meetings or anything personal, don't agree to anything: just say I'll get back to them, and notify me.",
                repeatKind: .minutes, everyMinutes: 15, usesApps: true, secretary: true),
    ]
}

struct RoutineRun: Codable, Identifiable {
    var id = UUID()
    var routineID: UUID
    var name: String
    var started: Date
    var finished: Date
    var result: String
    var log: [String]
    var cost: Double
    var needsAttention: Bool
}

@MainActor
final class Routines: ObservableObject {
    static let shared = Routines()
    @Published var running: Set<UUID> = []
    private var timer: Timer?
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var sessions: [UUID: ChatSession] = [:]
    private let store = Store.shared

    func start() {
        for i in store.routines.indices where store.routines[i].nextRun == nil {
            store.routines[i].nextRun = store.routines[i].next(after: Date())
        }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { _ in
            MainActor.assumeIsolated { Routines.shared.tick() }
        }
        AutoContinue.shared.start()   // chats paused at Claude Code's limit resume on the same schedule
    }

    private func tick() {
        let now = Date()
        for r in store.routines where r.enabled && !running.contains(r.id) {
            guard let due = r.nextRun, due <= now else { continue }
            if r.usesApps {
                // Using apps moves the mouse and types, so wait until you're away (and one at a time).
                let away = Mac.idleSeconds >= 90 && !Mac.screenLocked
                let free = !AppDelegate.shared.session.busy && !store.routines.contains { running.contains($0.id) && $0.usesApps }
                guard away && free else {
                    if now.timeIntervalSince(due) > 30 * 60 { reschedule(r.id, from: now, ran: false) }  // missed this slot
                    continue
                }
            }
            run(r)
        }
    }

    func run(_ r: Routine) {
        guard !running.contains(r.id) else { return }
        running.insert(r.id)
        reschedule(r.id, from: Date(), ran: true)
        let session = ChatSession(routine: r)
        let front = NSWorkspace.shared.frontmostApplication
        session.setContext(CapturedContext(app: front, appName: front?.localizedName ?? "No app"))
        sessions[r.id] = session
        let costBefore = store.totals(since: .distantPast).cost
        let started = Date()
        if r.usesApps { Mac.notify("\(Brand.name) is running “\(r.name)”", "It's using apps for a moment. Press ⌥Esc to stop.") }
        // A routine that hangs (network, a frozen app) must not sit in "1 running" forever.
        let limitMinutes = r.usesApps ? 15 : 10
        Task {
            try? await Task.sleep(for: .seconds(limitMinutes * 60))
            guard self.sessions[r.id] === session else { return }
            session.add(.error, "Stopped: this routine ran for more than \(limitMinutes) minutes.")
            self.stop(r.id)
        }
        tasks[r.id] = Task {
            let (answer, log) = await session.runHeadless(r.instruction)
            guard self.sessions[r.id] === session else { return }   // already cleared by stop()
            let run = RoutineRun(routineID: r.id, name: r.name, started: started, finished: Date(),
                                 result: answer.isEmpty ? "(no result)" : answer, log: log,
                                 cost: max(0, self.store.totals(since: .distantPast).cost - costBefore),
                                 needsAttention: session.needsAttention)
            if run.needsAttention { self.store.logEvent("routine_attention", r.name) }
            self.store.routineRuns.append(run)
            if self.store.routineRuns.count > 300 { self.store.routineRuns.removeFirst(self.store.routineRuns.count - 300) }
            self.store.record("⏱", "Routine “\(r.name)” ran")
            self.running.remove(r.id)
            self.sessions[r.id] = nil
            self.tasks[r.id] = nil
            Mac.notify(run.needsAttention ? "“\(r.name)” needs you" : "“\(r.name)” finished", run.result.clipped(180))
            Announcer.shared.routineFinished(r.name, needsYou: run.needsAttention)
            PhoneServer.shared.recordCompletion(kind: "routine", title: r.name,
                                                status: run.needsAttention ? "needsYou" : "done", summary: run.result)
        }
    }

    func liveSession(_ id: UUID) -> ChatSession? { sessions[id] }

    func stop(_ id: UUID) {
        if let s = sessions[id], s.busy {
            // Ends runHeadless at once; the run's task then records the result as usual.
            s.stop()
        } else {
            // Stuck before the run began: nothing will finish it, so clear it here.
            tasks[id]?.cancel()
            running.remove(id)
            sessions[id] = nil
            tasks[id] = nil
        }
    }

    func stopAll() {
        for id in running { stop(id) }
    }

    private func reschedule(_ id: UUID, from d: Date, ran: Bool) {
        guard let i = store.routines.firstIndex(where: { $0.id == id }) else { return }
        if ran { store.routines[i].lastRun = d }
        store.routines[i].nextRun = store.routines[i].next(after: d)
    }
}
