// The JSON the Mac's control connection sends (mac/sources/PhoneRelay.swift, PhoneServer.api).
import Foundation

struct MacStatus: Decodable, Equatable, Sendable {
    var name: String
    var busy: Bool
    var routinesRunning: Int
    var allowUntil: Date?
    var today: Double
    var month: Double
    var budget: Double
    var screenAllowed: Bool
    // Newer Macs only; older ones leave these out.
    var battery: Battery?
    var now: [NowItem]?
    var questionsToday: Int?
    var routineRunsToday: Int?

    /// The running items with ids that are unique even if two have the same name.
    var nowItems: [NowItem] { NowItem.uniqued(now ?? []) }
}

/// The Mac's battery (absent on a Mac without one).
struct Battery: Decodable, Equatable, Sendable {
    var percent: Int
    var onBattery: Bool
    var charging: Bool
    var minutesLeft: Int?
}

/// One thing Jarvis is doing right now on the Mac: a chat, an iPhone chat, a routine or a background task.
struct NowItem: Decodable, Equatable, Identifiable, Sendable {
    var kind: String
    var title: String
    var step: String
    var needsYou: Bool
    /// The Mac's id for acting on it (stop, approve). Older Macs don't send one.
    var serverID: String?
    /// The step waiting for approval, if any (newer Macs).
    var approval: NowApproval?
    var id: String

    /// Whether the phone can stop or approve it: only with the Mac's id.
    var actionable: Bool { serverID != nil }

    private enum CodingKeys: String, CodingKey { case id, kind, title, step, needsYou, approval }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        kind = try c.decode(String.self, forKey: .kind)
        title = try c.decode(String.self, forKey: .title)
        step = try c.decodeIfPresent(String.self, forKey: .step) ?? ""
        needsYou = try c.decodeIfPresent(Bool.self, forKey: .needsYou) ?? false
        serverID = try c.decodeIfPresent(String.self, forKey: .id)
        approval = try c.decodeIfPresent(NowApproval.self, forKey: .approval)
        id = serverID ?? "\(kind)|\(title)"
    }

    /// Makes ids unique: two background tasks with the same title from an older Mac get "#2", "#3"…
    static func uniqued(_ items: [NowItem]) -> [NowItem] {
        var seen: [String: Int] = [:]
        return items.map { item in
            var item = item
            let n = (seen[item.id] ?? 0) + 1
            seen[item.id] = n
            if n > 1 { item.id += "#\(n)" }
            return item
        }
    }

    var icon: String {
        switch kind {
        case "routine": return "clock.arrow.2.circlepath"
        case "task": return "square.stack"
        case "phone": return "iphone"
        default: return "bubble.left"
        }
    }
}

/// A serious step waiting for approval on the Mac.
struct NowApproval: Decodable, Equatable, Sendable {
    var itemId: String
    var text: String
    var detail: String?
    var risky: Bool?
    var canGrant: Bool?
    /// Set when the Mac offers "Always allow" for this exact action.
    var alwaysKey: String?
}

/// An action the Mac runs without asking (GET /api/always-allow).
struct AlwaysAllowEntry: Decodable, Identifiable, Equatable, Sendable {
    var key: String
    var label: String
    var added: Date?
    var id: String { key }
}

struct AlwaysAllowList: Decodable, Sendable { var entries: [AlwaysAllowEntry] }

/// Something that finished on the Mac: a background task, a routine or an iPhone chat (GET /api/events/<since>).
struct CompletionEvent: Decodable, Equatable, Sendable {
    var seq: Int
    var kind: String
    var title: String
    var status: String     // done, stopped, failed, needsYou
    var summary: String
    var finished: Date?
}

struct EventsFeed: Decodable, Equatable, Sendable {
    var latest: Int
    var events: [CompletionEvent]
}

struct ChatStart: Decodable, Sendable { var chatId: String }

struct ChatState: Decodable, Equatable, Sendable {
    var busy: Bool
    var app: String
    var items: [ChatItem]
}

struct ChatItem: Decodable, Identifiable, Equatable, Sendable {
    enum Role: String, Decodable, Sendable { case user, assistant, activity, error, approval, thinking }
    enum Status: String, Decodable, Sendable { case pending, allowed, denied }

    var id: String
    var role: Role
    var text: String
    var risky: Bool
    var status: Status
    var canGrant: Bool
    var rating: Int
    var detail: String?
    /// Set when the Mac offers "Always allow" for this exact action.
    var alwaysKey: String?

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        // Unknown roles from a newer Mac show as activity lines instead of failing the whole chat.
        role = Role(rawValue: try c.decode(String.self, forKey: .role)) ?? .activity
        text = try c.decode(String.self, forKey: .text)
        risky = try c.decodeIfPresent(Bool.self, forKey: .risky) ?? false
        status = Status(rawValue: try c.decodeIfPresent(String.self, forKey: .status) ?? "") ?? .pending
        canGrant = try c.decodeIfPresent(Bool.self, forKey: .canGrant) ?? false
        rating = try c.decodeIfPresent(Int.self, forKey: .rating) ?? 0
        detail = try c.decodeIfPresent(String.self, forKey: .detail)
        alwaysKey = try c.decodeIfPresent(String.self, forKey: .alwaysKey)
    }

    private enum CodingKeys: String, CodingKey { case id, role, text, risky, status, canGrant, rating, detail, alwaysKey }
}

struct PastChat: Decodable, Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var date: Date?
    var turns: Int
    /// A reply or task is still running for this chat on the Mac. Nil from older Macs.
    var running: Bool?
}

struct Routine: Decodable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var schedule: String
    var enabled: Bool
    var usesApps: Bool
    var secretary: Bool
    var running: Bool
    var nextRun: Date?
    var lastRun: Date?
}

struct RoutineRun: Decodable, Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var finished: Date?
    var result: String
    var needsAttention: Bool
    var cost: Double
}

struct Lead: Decodable, Identifiable, Equatable, Sendable {
    enum Status: String, CaseIterable { case new = "New", contacted = "Contacted", replied = "Replied", notFit = "Not a fit" }
    var id: String
    var handle: String
    var platform: String
    var url: String
    var quote: String
    var why: String
    var fit: Int
    var message: String
    var postDate: String
    var status: String
    var found: Date?
}

struct AllowHour: Decodable, Sendable { var allowUntil: Date? }

// MARK: Details tab (read-only)

/// Something Jarvis remembers (GET /api/memory).
struct MemoryEntry: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var text: String
    var created: Date?
}

/// A standing rule (GET /api/rules).
struct RuleEntry: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var text: String
    var enabled: Bool
    var created: Date?
}

/// Something Jarvis did (GET /api/history). The phone only shows it; undo stays on the Mac.
struct HistoryItem: Codable, Identifiable, Equatable, Sendable {
    var id: String
    var date: Date?
    var icon: String
    var summary: String
    var undone: Bool
}

/// Non-secret settings on the Mac (GET /api/settings-summary).
struct SettingsSummary: Codable, Equatable, Sendable {
    var monthlyBudget: Double
    var webSearchOn: Bool
    var quickActionsOn: Bool
    var blockedApps: [String]
    var blockedWords: Int
    var alwaysAllowed: Int
    var customCommands: Int
    var appStyles: Int
    var memories: Int
    var rules: Int
    var routines: Int
}

/// The Morning Briefing from /api/briefing: the Mac builds each card (headline, one-line summary, rows) and the
/// plain-text Daily report, so the iPhone shows exactly what the Mac would.
struct Briefing: Decodable, Equatable, Sendable {
    struct Section: Decodable, Equatable, Identifiable, Sendable {
        struct Row: Decodable, Equatable, Identifiable, Sendable {
            var id: String
            var time: String
            var title: String
            var detail: String?
        }
        var title: String
        var summary: String
        var rows: [Row]
        var id: String { title }
    }
    var date: Date
    var greeting: String?
    var summary: String?
    var headline: String
    var sections: [Section]
    var report: String
    var calendarAllowed: Bool
    var remindersAllowed: Bool
}
