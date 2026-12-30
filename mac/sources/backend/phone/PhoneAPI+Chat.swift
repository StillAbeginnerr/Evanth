// Phone routes for chatting: status, the briefing, sending a message, its live items, and past chats.
import AppKit

@MainActor
extension PhoneServer {
    /// status, briefing, chat, chats.
    func chatRoute(_ request: PhoneRequest) async -> (String, Any)? {
        let store = Store.shared, p = request.parts, ok = "200 OK", body = request.body, str = request.str, missing = PhoneRequest.missing
        switch (request.method, p.count) {
        case ("GET", 1) where p[0] == "status":
            let cal = Calendar.current
            let dayStart = cal.startOfDay(for: Date())
            var questionsToday = 0
            for c in store.conversations { questionsToday += c.turns.filter { $0.role == "user" && $0.date >= dayStart }.count }
            let runsToday: Int = store.routineRuns.filter { $0.finished >= dayStart }.count
            return (ok, [
                "name": Host.current().localizedName ?? "Mac",
                "busy": remoteSessions.values.contains { $0.busy } || AppDelegate.shared.session.busy,
                "routinesRunning": Routines.shared.running.count,
                "allowUntil": iso(store.allowUntil.flatMap { $0 > Date() ? $0 : nil }),
                "today": store.totals(since: cal.startOfDay(for: Date())).cost,
                "month": store.monthCost,
                "budget": store.monthlyBudget,
                "screenAllowed": Mac.screenTrusted,
                "battery": batteryInfo() ?? NSNull(),
                "now": nowDoing(),
                "questionsToday": questionsToday,
                "routineRunsToday": runsToday,
            ] as [String: Any])

        case ("GET", 1) where p[0] == "briefing":
            return (ok, await Briefing.gather().json)

        case ("POST", 1) where p[0] == "chat":
            var text = str("text")
            let saved = Self.saveUploads(body["attachments"] as? [[String: Any]] ?? [])
            if !saved.isEmpty {
                let list = saved.map { "- \($0)" }.joined(separator: "\n")
                text = (text.isEmpty ? "Look at the attached files." : text) + "\n\nAttached files (read them with your tools):\n" + list
            }
            guard !text.isEmpty else { return ("400 Bad Request", ["error": "Empty message"]) }
            let (id, s) = remoteSessions[str("chatId")].map { (str("chatId"), $0) } ?? newSession()
            if s.busy { return ("409 Conflict", ["error": "\(Brand.name) is still working on the last message.", "chatId": id]) }
            s.attachImages = saved
            s.send(text)
            return (ok, ["chatId": id])

        case ("GET", 2) where p[0] == "chat":
            guard let s = remoteSessions[p[1]] else { return missing }
            return (ok, ["busy": s.busy, "app": s.context.appName, "items": s.items.map(item)] as [String: Any])

        case ("POST", 3) where p[0] == "chat":
            guard let s = remoteSessions[p[1]] else { return missing }
            switch p[2] {
            case "decide":
                guard let itemID = UUID(uuidString: str("itemId")) else { return ("400 Bad Request", ["error": "itemId"]) }
                let d: ChatSession.Decision = str("decision") == "allowHour" ? .allowHour : str("decision") == "allow" ? .allow : .deny
                s.decide(itemID, d)
            case "stop": s.stop()
            case "new": s.newChat()
            case "rate":
                if let itemID = UUID(uuidString: str("itemId")) { s.rate(itemID, (body["value"] as? Int) ?? 0) }
            default: return missing
            }
            return (ok, ["ok": true])

        case ("GET", 1) where p[0] == "chats":
            return (ok, store.recentChats(limit: 30).map { c -> [String: Any] in
                let title = (c.turns.first { $0.role == "user" }?.text ?? "Chat").replacingOccurrences(of: "\n", with: " ").clipped(90)
                return ["id": c.id.uuidString, "title": title, "date": iso(c.turns.last?.date ?? c.started), "turns": c.turns.count,
                        "running": chatRunning(c.id)]
            })

        case ("POST", 3) where p[0] == "chats" && p[2] == "resume":
            guard let conv = store.conversations.first(where: { $0.id.uuidString == p[1] }) else { return missing }
            let (id, s) = newSession()
            s.resume(conv)
            return (ok, ["chatId": id])
        default:
            return nil
        }
    }
}
