// The phone API: the request type, the shared helpers every route uses, and the dispatcher that picks the route.
import AppKit
import CryptoKit
import IOKit.ps
import Network

/// One request to the phone API: the method, the path after /api split into parts, and the JSON body.
struct PhoneRequest {
    static let missing: (String, Any) = ("404 Not Found", ["error": "Not found"])
    let method: String
    let parts: [String]
    let body: [String: Any]
    let signed: Bool

    init(method: String, path: String, body: [String: Any], signed: Bool) {
        self.method = method
        parts = Array(path.split(separator: "/").map(String.init).dropFirst())   // drop "api"
        self.body = body
        self.signed = signed
    }

    /// A text field from the body, trimmed; empty when missing.
    func str(_ key: String) -> String { (body[key] as? String ?? "").trimmed }
}

extension PhoneServer {
    func sendJSON(_ conn: NWConnection, _ code: String, _ value: Any) {
        let bytes = (try? JSONSerialization.data(withJSONObject: value)) ?? Data("{}".utf8)
        let head = "HTTP/1.1 \(code)\r\nContent-Type: application/json\r\nContent-Length: \(bytes.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(head.utf8) + bytes, completion: .contentProcessed { _ in conn.cancel() })
    }

    func alwaysAllowList() -> [[String: Any]] {
        Store.shared.alwaysAllowed.map { e -> [String: Any] in ["key": e.key, "label": e.label, "added": iso(e.added)] }
    }

    func iso(_ d: Date?) -> Any { d.map { ISO8601DateFormatter().string(from: $0) } ?? NSNull() }

    func item(_ i: ChatItem) -> [String: Any] {
        var d: [String: Any] = ["id": i.id.uuidString, "role": "\(i.role)", "text": i.text, "risky": i.risky,
                                "status": "\(i.status)", "canGrant": i.canGrant, "rating": i.rating]
        if let detail = i.detail { d["detail"] = detail }
        if let k = i.alwaysKey { d["alwaysKey"] = k }
        return d
    }

    func newSession() -> (String, ChatSession) {
        let s = ChatSession()
        s.remote = true
        let front = NSWorkspace.shared.frontmostApplication
        s.setContext(CapturedContext(app: front, appName: front?.localizedName ?? "No app"))
        let id = UUID().uuidString
        remoteSessions[id] = s
        s.onFinish = { [weak s] in
            guard let s else { return }
            let title = s.items.last { $0.role == .user }?.text ?? "Chat"
            let failed = s.items.last?.role == .error
            PhoneServer.shared.recordCompletion(kind: "phone", title: title, status: failed ? "failed" : "done",
                                                summary: s.items.last { $0.role == .assistant }?.text ?? "")
        }
        if remoteSessions.count > 20, let oldest = remoteSessions.keys.first(where: { $0 != id && !(remoteSessions[$0]?.busy ?? false) }) {
            remoteSessions[oldest] = nil
        }
        return (id, s)
    }

    /// The Mac's battery, or nil on a Mac without one.
    func batteryInfo() -> [String: Any]? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for src in list {
            guard let d = IOPSGetPowerSourceDescription(info, src)?.takeUnretainedValue() as? [String: Any],
                  let cap = d[kIOPSCurrentCapacityKey] as? Int else { continue }
            let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            var out: [String: Any] = ["percent": max > 0 ? cap * 100 / max : cap,
                                      "onBattery": (d[kIOPSPowerSourceStateKey] as? String) == kIOPSBatteryPowerValue,
                                      "charging": d[kIOPSIsChargingKey] as? Bool ?? false]
            if let mins = d[kIOPSTimeToEmptyKey] as? Int, mins > 0 { out["minutesLeft"] = mins }
            return out
        }
        return nil
    }

    /// Everything Jarvis is doing this moment, in the same words as the live strip under the Mac's bar.
    func nowDoing() -> [[String: Any]] {
        func row(_ kind: String, _ id: String, _ title: String, _ s: ChatSession) -> [String: Any] {
            var r: [String: Any] = ["id": id, "kind": kind, "title": title.replacingOccurrences(of: "\n", with: " ").clipped(70),
                                    "step": liveStep(s), "needsYou": s.items.contains { $0.role == .approval && $0.status == .pending }]
            if let a = s.items.last(where: { $0.role == .approval && $0.status == .pending }) {
                var ap: [String: Any] = ["itemId": a.id.uuidString, "text": a.text, "risky": a.risky, "canGrant": a.canGrant]
                if let d = a.detail { ap["detail"] = d }
                if let k = a.alwaysKey { ap["alwaysKey"] = k }
                r["approval"] = ap
            }
            return r
        }
        func title(_ s: ChatSession) -> String { s.items.first { $0.role == .user }?.text ?? "Chat" }
        var out: [[String: Any]] = []
        let main = AppDelegate.shared.session
        if main.busy { out.append(row("chat", "main", title(main), main)) }
        for (key, s) in remoteSessions where s.busy { out.append(row("phone", "phone-" + key, title(s), s)) }
        for id in Routines.shared.running {
            if let s = Routines.shared.liveSession(id) {
                out.append(row("routine", "routine-" + id.uuidString, Store.shared.routines.first { $0.id == id }?.name ?? "Routine", s))
            }
        }
        for t in BackgroundTasks.shared.tasks where t.finished == nil {
            var r = row("task", "task-" + t.id.uuidString, t.title, t.session)
            if !t.started { r["step"] = "Waiting to start" }
            out.append(r)
        }
        return out
    }

    /// True while a reply or task is still running for this saved chat (Mac bar, iPhone or background task).
    func chatRunning(_ id: UUID) -> Bool {
        let sessions = [AppDelegate.shared.session] + Array(remoteSessions.values)
            + BackgroundTasks.shared.tasks.filter { $0.finished == nil }.map(\.session)
        return sessions.contains { $0.busy && $0.conversationID == id }
    }

    /// Finds a running chat, iPhone chat, routine or background task by its "now" id, with how to stop it.
    func nowSession(_ id: String) -> (session: ChatSession, stop: () -> Void)? {
        if id == "main" { let s = AppDelegate.shared.session; return (s, { s.stop() }) }
        if id.hasPrefix("phone-"), let s = remoteSessions[String(id.dropFirst(6))] { return (s, { s.stop() }) }
        if id.hasPrefix("routine-"), let u = UUID(uuidString: String(id.dropFirst(8))), let s = Routines.shared.liveSession(u) {
            return (s, { Routines.shared.stop(u) })
        }
        if id.hasPrefix("task-"), let t = BackgroundTasks.shared.tasks.first(where: { $0.id.uuidString == String(id.dropFirst(5)) }) {
            return (t.session, { BackgroundTasks.shared.stop(t) })
        }
        return nil
    }

    /// `signed`: the request came from the Jarvis iPhone app (HMAC-signed), not a Shortcut with the plain access code.
    func api(_ method: String, _ path: String, _ body: [String: Any], signed: Bool = false) async -> (String, Any) {
        let request = PhoneRequest(method: method, path: path, body: body, signed: signed)
        if let reply = await chatRoute(request) { return reply }
        if let reply = await routineRoute(request) { return reply }
        if let reply = await approvalRoute(request) { return reply }
        if let reply = await detailRoute(request) { return reply }
        return PhoneRequest.missing
    }
}
