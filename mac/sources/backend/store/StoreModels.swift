// The records Jarvis saves on this Mac: memory, rules, history with undo, usage, commands, app styles, conversations.
import Foundation

struct MemoryItem: Codable, Identifiable, Equatable {
    var id: String
    var text: String
    var created: Date
}

struct RuleItem: Codable, Identifiable, Equatable {
    var id: String
    var text: String
    var enabled: Bool
    var created: Date
}

/// How to reverse a history entry.
enum UndoOp: Codable, Equatable {
    case deleteMemory(id: String)
    case restoreMemory(MemoryItem)
    case setMemoryText(id: String, text: String)
    case deleteRule(id: String)
    case restoreRule(RuleItem)
    case setRuleText(id: String, text: String)
    case removeReminder(id: String)
    case reopenReminder(id: String)
    case removeEvent(id: String)
}

struct HistoryEntry: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var icon: String
    var summary: String
    var undo: UndoOp?
    var undone = false
}

struct UsageRecord: Codable {
    var date: Date
    var input: Int
    var output: Int
    var cacheRead: Int
    var cacheWrite: Int
    var cost: Double
    var searches: Int?
}

/// A command you made yourself, used as /name in the bar.
struct CustomCommand: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var prompt: String
}

/// How Jarvis should write when you're in a given app.
struct AppStyle: Codable, Identifiable, Equatable {
    var id = UUID()
    var app: String
    var instruction: String
}

// Web search is billed at $10 per 1,000 searches.
let pricePerSearch = 0.01

/// One line of a past conversation, kept on this Mac so Jarvis can search it later.
struct ConvTurn: Codable {
    var date: Date
    var role: String  // "user" or "assistant"
    var text: String
    var app: String
}

struct Conversation: Codable, Identifiable {
    var id: UUID
    var started: Date
    var turns: [ConvTurn]
}

struct UsageTotals {
    var requests = 0
    var input = 0
    var output = 0
    var cost = 0.0
}
