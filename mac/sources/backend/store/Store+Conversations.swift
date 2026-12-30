// Past conversations: saving each turn, searching them, and the recent chats list.
import Foundation

@MainActor
extension Store {
    func logTurn(_ conversation: UUID, role: String, text: String, app: String) {
        let turn = ConvTurn(date: Date(), role: role, text: text, app: app)
        if let i = conversations.firstIndex(where: { $0.id == conversation }) {
            conversations[i].turns.append(turn)
        } else {
            conversations.append(Conversation(id: conversation, started: Date(), turns: [turn]))
        }
        // Keep 180 days, at most 1,000 conversations.
        let cutoff = Date().addingTimeInterval(-180 * 86400)
        conversations.removeAll { ($0.turns.last?.date ?? $0.started) < cutoff }
        if conversations.count > 1000 { conversations.removeFirst(conversations.count - 1000) }
    }

    /// One match from `searchHistory`: a question the user asked (with the app it was asked in) or an action Jarvis took.
    struct HistoryMatch {
        enum Kind { case question, action }
        let kind: Kind
        let date: Date
        let score: Int
        let app: String
        let icon: String
        let text: String
        let formatted: String
    }

    /// Keyword search over past conversations and actions. Returns the best matches, oldest first.
    func searchHistory(_ query: String, days: Double?) -> String {
        let hits = historyMatches(query, days: days)
        guard !hits.isEmpty else { return "No matches in past conversations or actions." }
        let best = hits.sorted { $0.score != $1.score ? $0.score > $1.score : $0.date > $1.date }.prefix(12)
        return best.sorted { $0.date < $1.date }.map(\.formatted).joined(separator: "\n\n")
    }

    /// Every match for `searchHistory`, unranked and uncapped. An empty query matches everything in the window.
    func historyMatches(_ query: String, days: Double?) -> [HistoryMatch] {
        let since = days.map { Date().addingTimeInterval(-$0 * 86400) } ?? .distantPast
        let words = query.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { $0.count > 1 }
        func score(_ s: String) -> Int {
            let l = s.lowercased()
            return words.isEmpty ? 1 : words.filter { l.contains($0) }.count
        }
        let fmt = DateFormatter()
        fmt.dateFormat = "EEE d MMM yyyy, HH:mm"
        var hits: [HistoryMatch] = []
        for c in conversations {
            for (i, t) in c.turns.enumerated() where t.role == "user" && t.date >= since {
                let next = i + 1 < c.turns.count ? c.turns[i + 1] : nil
                let answer = next?.role == "assistant" ? next!.text : ""
                let s = score(t.text + " " + answer)
                guard s > 0 else { continue }
                hits.append(HistoryMatch(kind: .question, date: t.date, score: s, app: t.app, icon: "", text: t.text,
                                         formatted: "[\(fmt.string(from: t.date)) · in \(t.app)]\nUser: \(t.text.clipped(400))\nJarvis: \(answer.clipped(900))"))
            }
        }
        for h in history where h.date >= since {
            let s = score(h.summary)
            guard s > 0 else { continue }
            hits.append(HistoryMatch(kind: .action, date: h.date, score: s, app: "", icon: h.icon, text: h.summary,
                                     formatted: "[\(fmt.string(from: h.date))] Action: \(h.summary.clipped(300))"))
        }
        return hits
    }

    /// Forget past conversations and the action history. Memory and rules stay.
    /// Past chats from the bar (not routine runs), most recent first.
    func recentChats(limit: Int) -> [Conversation] {
        conversations
            .filter { c in
                c.turns.contains { $0.role == "assistant" }
                    && !(c.turns.first?.text.hasPrefix("[Routine:") ?? false)
            }
            .sorted { ($0.turns.last?.date ?? $0.started) > ($1.turns.last?.date ?? $1.started) }
            .prefix(limit)
            .map { $0 }
    }

    func clearHistory() {
        conversations = []
        history = []
    }
}
