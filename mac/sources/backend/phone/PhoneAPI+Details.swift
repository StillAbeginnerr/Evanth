// Read-only phone routes for the Details tab: memory, rules, history and a non-secret settings summary.
import AppKit

@MainActor
extension PhoneServer {
    /// memory, rules, history, settings-summary.
    func detailRoute(_ request: PhoneRequest) async -> (String, Any)? {
        let store = Store.shared, p = request.parts, ok = "200 OK"
        switch (request.method, p.count) {
        case ("GET", 1) where p[0] == "memory":
            return (ok, store.memories.map { m -> [String: Any] in
                ["id": m.id, "text": m.text, "created": iso(m.created)]
            })

        case ("GET", 1) where p[0] == "rules":
            return (ok, store.rules.map { r -> [String: Any] in
                ["id": r.id, "text": r.text, "enabled": r.enabled, "created": iso(r.created)]
            })

        case ("GET", 1) where p[0] == "history":
            return (ok, store.history.suffix(50).reversed().map { h -> [String: Any] in
                ["id": h.id.uuidString, "date": iso(h.date), "icon": h.icon, "summary": h.summary,
                 "undone": h.undone, "canUndo": h.undo != nil && !h.undone]
            })

        case ("GET", 1) where p[0] == "settings-summary":
            // Non-secret settings only: never the access code, API keys or other credentials.
            return (ok, [
                "monthlyBudget": store.monthlyBudget,
                "webSearchOn": store.webSearchOn,
                "quickActionsOn": store.quickActionsOn,
                "blockedApps": store.blockedApps,
                "blockedWords": store.blockedWords.count,
                "alwaysAllowed": store.alwaysAllowed.count,
                "customCommands": store.customCommands.count,
                "appStyles": store.appStyles.count,
                "memories": store.memories.count,
                "rules": store.rules.count,
                "routines": store.routines.count,
            ] as [String: Any])
        default:
            return nil
        }
    }
}
