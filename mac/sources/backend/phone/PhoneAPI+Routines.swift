// Phone routes for routines, their runs, saved leads, and the completion feed behind notifications.
import AppKit

@MainActor
extension PhoneServer {
    /// routines, runs, leads, events.
    func routineRoute(_ request: PhoneRequest) async -> (String, Any)? {
        let store = Store.shared, p = request.parts, ok = "200 OK", str = request.str, missing = PhoneRequest.missing
        switch (request.method, p.count) {
        case ("GET", 1) where p[0] == "routines":
            return (ok, store.routines.map { r -> [String: Any] in
                ["id": r.id.uuidString, "name": r.name, "schedule": r.scheduleText, "enabled": r.enabled,
                 "usesApps": r.usesApps, "secretary": r.secretary, "running": Routines.shared.running.contains(r.id),
                 "nextRun": iso(r.nextRun), "lastRun": iso(r.lastRun)]
            })

        case ("POST", 3) where p[0] == "routines" && p[2] == "run":
            guard let r = store.routines.first(where: { $0.id.uuidString == p[1] }) else { return missing }
            Routines.shared.run(r)
            return (ok, ["ok": true])

        case ("GET", 1) where p[0] == "runs":
            return (ok, store.routineRuns.suffix(40).reversed().map { r -> [String: Any] in
                ["id": r.id.uuidString, "name": r.name, "finished": iso(r.finished), "result": r.result,
                 "needsAttention": r.needsAttention, "cost": r.cost]
            })

        case ("GET", 1) where p[0] == "leads":
            return (ok, store.leads.sorted { $0.fit != $1.fit ? $0.fit > $1.fit : $0.found > $1.found }.map { l -> [String: Any] in
                ["id": l.id.uuidString, "handle": l.handle, "platform": l.platform, "url": l.url, "quote": l.quote,
                 "why": l.why, "fit": l.fit, "message": l.message, "postDate": l.postDate ?? "", "status": l.status.rawValue,
                 "found": iso(l.found)]
            })

        case ("POST", 2) where p[0] == "leads":
            guard let i = store.leads.firstIndex(where: { $0.id.uuidString == p[1] }),
                  let status = Lead.Status(rawValue: str("status")) else { return missing }
            store.leads[i].status = status
            return (ok, ["ok": true])

        case ("GET", 1) where p[0] == "events", ("GET", 2) where p[0] == "events":
            // Completions after a sequence number: /api/events/<since>. Without one, just the latest number.
            let since = p.count == 2 ? Int(p[1]) ?? 0 : Int.max
            let latest = (events.last?["seq"] as? Int) ?? 0
            return (ok, ["latest": latest, "events": events.filter { ($0["seq"] as? Int ?? 0) > since }] as [String: Any])
        default:
            return nil
        }
    }
}
