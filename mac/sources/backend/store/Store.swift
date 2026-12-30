// Local data: memory, rules, history (with undo), usage, saved as JSON in Application Support.
import Foundation

@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    let dir: URL

    @Published var memories: [MemoryItem] = [] { didSet { save(memories, "memory.json") } }
    @Published var rules: [RuleItem] = [] { didSet { save(rules, "rules.json") } }
    @Published var history: [HistoryEntry] = [] { didSet { save(history, "history.json") } }
    @Published var usage: [UsageRecord] = [] { didSet { save(usage, "usage.json") } }
    @Published var conversations: [Conversation] = [] { didSet { save(conversations, "conversations.json") } }
    @Published var monthlyBudget: Double {
        didSet { UserDefaults.standard.set(monthlyBudget, forKey: "monthlyBudget") }
    }

    init() {
        dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("\(Brand.name)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        monthlyBudget = UserDefaults.standard.object(forKey: "monthlyBudget") as? Double ?? 5
        memories = load("memory.json") ?? []
        rules = load("rules.json") ?? []
        history = load("history.json") ?? []
        usage = load("usage.json") ?? []
        conversations = load("conversations.json") ?? []
        customCommands = load("commands.json") ?? []
        routines = load("routines.json") ?? []
        routineRuns = load("routine-runs.json") ?? []
        leads = load("leads.json") ?? []
        events = load("usage-signals.json") ?? []
        suggestions = load("suggestions.json") ?? []
        lessons = load("lessons.json") ?? []
        lastReflection = UserDefaults.standard.object(forKey: "lastReflection") as? Date
        leadProfile = UserDefaults.standard.string(forKey: "leadProfile") ?? Lead.defaultProfile
        appStyles = load("app-styles.json") ?? []
        blockedApps = load("blocked-apps.json") ?? ["1Password", "Bitwarden", "Keychain Access", "Passwords"]
        blockedWords = load("blocked-words.json") ?? ["bank", "paypal", "password", "wallet"]
        alwaysAllowed = (load("always-allowed.json") ?? [AlwaysAllowEntry]()).filter { !AlwaysAllow.neverAllowed($0.key) }
        let d = UserDefaults.standard
        webSearchOn = d.object(forKey: "webSearchOn") as? Bool ?? true
        quickActionsOn = d.object(forKey: "quickActionsOn") as? Bool ?? true
    }

    // MARK: Persistence

    private func save<T: Encodable>(_ value: T, _ name: String) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = .prettyPrinted
        if let data = try? enc.encode(value) {
            try? data.write(to: dir.appendingPathComponent(name), options: .atomic)
        }
    }

    private func load<T: Decodable>(_ name: String) -> T? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(T.self, from: data)
    }

    /// Short ids like m1 or r4 that Claude can refer to. Never reused.
    func nextID(_ prefix: String) -> String {
        let key = "next-\(prefix)"
        let n = max(1, UserDefaults.standard.integer(forKey: key))
        UserDefaults.standard.set(n + 1, forKey: key)
        return "\(prefix)\(n)"
    }

    // MARK: History

    func record(_ icon: String, _ summary: String, undo: UndoOp? = nil) {
        history.append(HistoryEntry(icon: icon, summary: summary, undo: undo))
        if history.count > 500 { history.removeFirst(history.count - 500) }
    }

    func undo(_ entry: HistoryEntry) {
        guard let op = entry.undo, !entry.undone,
              let i = history.firstIndex(where: { $0.id == entry.id }) else { return }
        switch op {
        case .deleteMemory(let id):
            _ = deleteMemory(id, log: false)
        case .restoreMemory(let m):
            if !memories.contains(where: { $0.id == m.id }) {
                memories.append(m)
                memories.sort { $0.created < $1.created }
            }
        case .setMemoryText(let id, let text):
            if let j = memories.firstIndex(where: { $0.id == id }) { memories[j].text = text }
        case .deleteRule(let id):
            _ = deleteRule(id, log: false)
        case .restoreRule(let r):
            if !rules.contains(where: { $0.id == r.id }) {
                rules.append(r)
                rules.sort { $0.created < $1.created }
            }
        case .setRuleText(let id, let text):
            if let j = rules.firstIndex(where: { $0.id == id }) { rules[j].text = text }
        case .removeReminder(let id):
            Today.shared.removeReminder(id: id)
        case .reopenReminder(let id):
            Today.shared.reopenReminder(id: id)
        case .removeEvent(let id):
            Today.shared.removeEvent(id: id)
        }
        history[i].undone = true
    }

    // MARK: Learning (usage signals and improvement suggestions)

    @Published var events: [UsageEvent] = [] { didSet { save(events, "usage-signals.json") } }
    @Published var suggestions: [Suggestion] = [] { didSet { save(suggestions, "suggestions.json") } }
    @Published var lessons: [Lesson] = [] { didSet { save(lessons, "lessons.json") } }
    @Published var lastReflection: Date? { didSet { UserDefaults.standard.set(lastReflection, forKey: "lastReflection") } }

    func logEvent(_ kind: String, _ detail: String = "", app: String = "") {
        events.append(UsageEvent(kind: kind, detail: detail.clipped(300), app: app))
        if events.count > 3000 { events.removeFirst(events.count - 3000) }
    }

    // MARK: Leads (early users found by the lead finder)

    @Published var leads: [Lead] = [] { didSet { save(leads, "leads.json") } }
    @Published var leadProfile = "" { didSet { UserDefaults.standard.set(leadProfile, forKey: "leadProfile") } }

    /// Adds a lead unless the same post or person is already on the list.
    func addLead(_ lead: Lead) -> Bool {
        let key = Lead.normalize(lead.url)
        let who = (lead.platform + "/" + lead.handle).lowercased()
        if leads.contains(where: { Lead.normalize($0.url) == key || ($0.platform + "/" + $0.handle).lowercased() == who }) {
            return false
        }
        leads.append(lead)
        return true
    }

    // MARK: Routines and the 1-hour permission

    @Published var routines: [Routine] = [] { didSet { save(routines, "routines.json") } }
    @Published var routineRuns: [RoutineRun] = [] { didSet { save(routineRuns, "routine-runs.json") } }
    /// "Allow for 1 hour": serious steps (except money and deleting) run without asking until then.
    @Published var allowUntil: Date?
    /// "Always allow": exact actions (tool + command or app) that run without a card. Added only from the
    /// iPhone after Face ID or passcode; the Mac can list and revoke them.
    @Published var alwaysAllowed: [AlwaysAllowEntry] = [] { didSet { save(alwaysAllowed, "always-allowed.json") } }

    // MARK: Commands, app styles, blocked apps

    @Published var customCommands: [CustomCommand] = [] { didSet { save(customCommands, "commands.json") } }
    @Published var appStyles: [AppStyle] = [] { didSet { save(appStyles, "app-styles.json") } }
    @Published var blockedApps: [String] = [] { didSet { save(blockedApps, "blocked-apps.json") } }
    @Published var blockedWords: [String] = [] { didSet { save(blockedWords, "blocked-words.json") } }
    @Published var webSearchOn = true { didSet { UserDefaults.standard.set(webSearchOn, forKey: "webSearchOn") } }
    @Published var quickActionsOn = true { didSet { UserDefaults.standard.set(quickActionsOn, forKey: "quickActionsOn") } }
}
