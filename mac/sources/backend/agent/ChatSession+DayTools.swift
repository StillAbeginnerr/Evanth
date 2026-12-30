// Tools for the user's day: reminders, calendar, the briefing, notifications, the task plan and saved leads.
import AppKit

@MainActor
extension ChatSession {
    /// Reminders and Calendar.
    func runDayTool(_ call: ToolCall) async throws -> [String: Any]? {
        let arg = call.arg, ok = call.ok, fail = call.fail
        switch call.name {
        case "add_reminder":
            guard !arg("title").isEmpty else { return fail("title is empty") }
            var due: (date: Date, hasTime: Bool)?
            if !arg("due").isEmpty {
                guard let d = Today.parse(arg("due")) else { return fail("Couldn't read due \"\(arg("due"))\". Use YYYY-MM-DD HH:mm.") }
                due = d
            }
            guard await Today.shared.requestReminders() else { return fail(Today.remindersDenied) }
            let t = try Today.shared.addReminder(title: arg("title"), due: due, notes: arg("notes"), list: arg("list"))
            let when = t.due.map { " · " + Today.say($0, time: t.hasTime) } ?? ""
            add(.activity, "☑︎ Added to Reminders: \(t.title)\(when)")
            store.record("☑︎", "Added to Reminders (\(t.list)): \(t.title)\(when)", undo: .removeReminder(id: t.id))
            return ok("Added to \(t.list)\(when). Id \(t.id).")
        case "list_reminders":
            guard await Today.shared.requestReminders() else { return fail(Today.remindersDenied) }
            var by: Date?
            if !arg("due_by").isEmpty {
                guard let d = Today.parse(arg("due_by")) else { return fail("Couldn't read due_by \"\(arg("due_by"))\".") }
                by = d.hasTime ? d.date : Calendar.current.date(byAdding: .day, value: 1, to: d.date)
            }
            let items = await Today.shared.openReminders(dueBy: by)
            add(.activity, "☑︎ Checked Reminders · \(items.count) open")
            return ok(Today.describe(Array(items.prefix(60))))
        case "complete_reminder":
            guard await Today.shared.requestReminders() else { return fail(Today.remindersDenied) }
            let title = try Today.shared.completeReminder(id: arg("reminder_id"))
            add(.activity, "✓ Done: \(title)")
            store.record("☑︎", "Marked done in Reminders: \(title)", undo: .reopenReminder(id: arg("reminder_id")))
            return ok("Marked done.")
        case "add_event":
            guard !arg("title").isEmpty, let start = Today.parse(arg("start")) else {
                return fail("title and a start like YYYY-MM-DD HH:mm are required.")
            }
            var end: Date?
            if !arg("end").isEmpty {
                guard let e = Today.parse(arg("end")), e.date > start.date else { return fail("end must be after start.") }
                end = e.date
            }
            guard await Today.shared.requestCalendar() else { return fail(Today.calendarDenied) }
            let e = try Today.shared.addEvent(title: arg("title"), start: start, end: end, location: arg("location"),
                                              notes: arg("notes"), calendar: arg("calendar"))
            let when = Today.say(e.start, time: !e.allDay)
            add(.activity, "📅 Added to \(e.calendar): \(e.title) · \(when)")
            store.record("📅", "Added to Calendar (\(e.calendar)): \(e.title) · \(when)", undo: .removeEvent(id: e.id))
            return ok("Added to \(e.calendar), \(when)\(e.allDay ? " (all day)" : "").")
        case "list_events":
            guard let from = Today.parse(arg("from")), let to = Today.parse(arg("to")) else {
                return fail("from and to must look like YYYY-MM-DD or YYYY-MM-DD HH:mm.")
            }
            guard await Today.shared.requestCalendar() else { return fail(Today.calendarDenied) }
            let end = to.hasTime ? to.date : Calendar.current.date(byAdding: .day, value: 1, to: to.date)!
            let items = Today.shared.events(from: from.date, to: end)
            add(.activity, "📅 Checked Calendar · \(items.count) event\(items.count == 1 ? "" : "s")")
            return ok(Today.describe(Array(items.prefix(80))))
        default:
            return try await runAssistantTool(call)
        }
    }

    /// The morning briefing, notifications, the task plan and saved leads.
    private func runAssistantTool(_ call: ToolCall) async throws -> [String: Any]? {
        let arg = call.arg, ok = call.ok, fail = call.fail, input = call.input
        switch call.name {
        case "morning_briefing":
            let b = await Briefing.gather(ask: true)
            add(.activity, "📰 Prepared the morning briefing")
            return ok(b.text)
        case "notify_user":
            let msg = arg("message")
            guard !msg.isEmpty else { return fail("message is empty") }
            Mac.notify(routine.map { "\(Brand.name) · \($0.name)" } ?? Brand.name, msg)
            if (input["urgent"] as? Bool) == true { needsAttention = true }
            add(.activity, "🔔 Notified you: \(msg)")
            store.record("🔔", "Notified: \(msg)")
            return ok("Notification sent.")
        case "update_plan":
            let steps = (input["steps"] as? [[String: Any]] ?? []).compactMap { st -> (String, Bool)? in
                guard let t = (st["text"] as? String)?.trimmed, !t.isEmpty else { return nil }
                return (t, st["done"] as? Bool ?? false)
            }
            guard !steps.isEmpty else { return fail("steps is empty") }
            let done = steps.filter(\.1).count
            let next = steps.first { !$0.1 }?.0
            let text = "📋 Plan \(done)/\(steps.count)" + (next.map { " · now: \($0)" } ?? " · all done")
            if let pid = planItemID, let i = items.firstIndex(where: { $0.id == pid }) {
                items[i].text = text
                tick += 1
            } else {
                add(.activity, text)
                planItemID = items.last?.id
            }
            return ok("Plan shown to the user.")
        case "save_lead":
            let url = arg("url")
            guard let u = URL(string: url), ["http", "https"].contains(u.scheme?.lowercased() ?? "") else {
                return fail("url must be a full http(s) link to the public post.")
            }
            let fit = max(1, min(5, (input["fit"] as? NSNumber)?.intValue ?? 3))
            let lead = Lead(handle: arg("handle"), platform: arg("platform"), url: url, quote: arg("quote"),
                            why: arg("why"), fit: fit, message: input["message"] as? String ?? "",
                            postDate: arg("post_date").isEmpty ? nil : arg("post_date"))
            guard !lead.handle.isEmpty, !lead.quote.isEmpty else { return fail("handle and quote are required.") }
            guard store.addLead(lead) else { return ok("Already on the list; find someone else.") }
            add(.activity, "🎯 Lead saved: \(lead.handle) · \(lead.platform) · fit \(fit)/5")
            return ok("Saved.")
        default:
            return nil
        }
    }
}
