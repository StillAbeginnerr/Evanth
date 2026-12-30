// Phone routes for approvals: answer or stop anything running, allow for an hour, and "Always allow".
import AppKit

@MainActor
extension PhoneServer {
    /// now, allow-hour, always-allow.
    func approvalRoute(_ request: PhoneRequest) async -> (String, Any)? {
        let store = Store.shared, p = request.parts, ok = "200 OK", signed = request.signed, str = request.str, missing = PhoneRequest.missing
        switch (request.method, p.count) {
        case ("POST", 3) where p[0] == "now":
            // Approve, deny or stop anything running on the Mac, not only chats started from the iPhone.
            guard let found = nowSession(p[1]) else { return missing }
            switch p[2] {
            case "decide":
                guard let itemID = UUID(uuidString: str("itemId")),
                      found.session.items.contains(where: { $0.id == itemID && $0.role == .approval && $0.status == .pending })
                else { return ("409 Conflict", ["error": "That step isn't waiting any more."]) }
                let d: ChatSession.Decision = str("decision") == "allowHour" ? .allowHour : str("decision") == "allow" ? .allow : .deny
                found.session.decide(itemID, d)
            case "stop": found.stop()
            default: return missing
            }
            return (ok, ["ok": true])

        case ("POST", 1) where p[0] == "allow-hour":
            store.allowUntil = str("action") == "revoke" ? nil : Date().addingTimeInterval(3600)
            return (ok, ["allowUntil": iso(store.allowUntil)])

        case ("GET", 1) where p[0] == "always-allow":
            return (ok, ["entries": alwaysAllowList()])

        case ("POST", 1) where p[0] == "always-allow":
            let key = str("key")
            switch str("action") {
            case "revoke":
                store.revokeAlwaysAllowed(key)
                store.record("🔒", "Stopped always allowing an action")
            case "add":
                // Only the signed iPhone app, after the phone confirmed Face ID or passcode, and only for an
                // action that is waiting for approval right now and was offered "Always allow".
                guard signed, str("confirmed") == "deviceOwner" else {
                    return ("403 Forbidden", ["error": "Confirm with Face ID or your passcode in the \(Brand.name) app."])
                }
                let pending = nowDoing().compactMap { $0["approval"] as? [String: Any] }
                    .first { ($0["alwaysKey"] as? String) == key && !key.isEmpty }
                guard let pending, let label = pending["text"] as? String,
                      store.addAlwaysAllowed(key: key, label: label) else {
                    return ("409 Conflict", ["error": "This action can't be always allowed."])
                }
                store.record("🔓", "Always allow: \(label.clipped(100))")
            default:
                return ("400 Bad Request", ["error": "action must be add or revoke"])
            }
            return (ok, ["entries": alwaysAllowList()])
        default:
            return nil
        }
    }
}
