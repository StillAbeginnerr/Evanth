// To-dos and calendar through Apple Reminders and Apple Calendar (EventKit), so everything syncs to iPhone,
// plus the unread Apple Mail inbox for the morning brief. Nothing here deletes anything.
import AppKit
import EventKit

struct TodoItem: Sendable {
    let id: String
    let title: String
    let due: Date?
    let hasTime: Bool
    let list: String
}

struct EventItem: Sendable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let calendar: String
    let location: String?
}

struct MailItem: Sendable {
    let sender: String
    let subject: String
    let snippet: String
}

final class Today: @unchecked Sendable {
    static let shared = Today()
    private let store = EKEventStore()

    // MARK: Access

    var remindersAllowed: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }
    var calendarAllowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    /// Asks once; afterwards macOS remembers the answer (change it in System Settings → Privacy).
    func requestReminders() async -> Bool {
        if remindersAllowed { return true }
        return (try? await store.requestFullAccessToReminders()) ?? false
    }

    func requestCalendar() async -> Bool {
        if calendarAllowed { return true }
        return (try? await store.requestFullAccessToEvents()) ?? false
    }

    static let remindersDenied = "\(Brand.name) doesn't have access to Reminders. Ask the user to allow it in System Settings → Privacy & Security → Reminders (or Settings → Today in \(Brand.name))."
    static let calendarDenied = "\(Brand.name) doesn't have access to Calendar. Ask the user to allow it in System Settings → Privacy & Security → Calendars (or Settings → Today in \(Brand.name))."

    // MARK: Dates

    /// Accepts "2026-12-11 10:00", "2026-12-11T10:00", "2026-12-11T10:00:00" (local time) or "2026-12-11" (date only).
    static func parse(_ s: String) -> (date: Date, hasTime: Bool)? {
        let t = s.trimmed.replacingOccurrences(of: "T", with: " ")
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        for (fmt, time) in [("yyyy-MM-dd HH:mm:ss", true), ("yyyy-MM-dd HH:mm", true), ("yyyy-MM-dd", false)] {
            f.dateFormat = fmt
            if let d = f.date(from: t) { return (d, time) }
        }
        return nil
    }

    static func say(_ d: Date, time: Bool = true) -> String {
        let f = DateFormatter()
        f.locale = .current
        let cal = Calendar.current
        let day: String
        if cal.isDateInToday(d) { day = "today" }
        else if cal.isDateInTomorrow(d) { day = "tomorrow" }
        else if cal.isDateInYesterday(d) { day = "yesterday" }
        else { f.dateFormat = "EEE d MMM"; day = f.string(from: d) }
        guard time else { return day }
        f.dateFormat = "h:mm a"
        return "\(day) \(f.string(from: d))"
    }

    // MARK: Reminders

    func addReminder(title: String, due: (date: Date, hasTime: Bool)?, notes: String?, list: String?) throws -> TodoItem {
        let r = EKReminder(eventStore: store)
        r.title = title
        if let notes, !notes.isEmpty { r.notes = notes }
        r.calendar = reminderList(named: list) ?? store.defaultCalendarForNewReminders()
        guard r.calendar != nil else { throw JarvisError("There's no Reminders list to add to.") }
        if let due {
            var comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due.date)
            if !due.hasTime { comps.hour = nil; comps.minute = nil }
            comps.timeZone = .current
            r.dueDateComponents = comps
            if due.hasTime { r.addAlarm(EKAlarm(absoluteDate: due.date)) }
        }
        try store.save(r, commit: true)
        return TodoItem(id: r.calendarItemIdentifier, title: title, due: due?.date, hasTime: due?.hasTime ?? false,
                        list: r.calendar.title)
    }

    /// Open reminders. With `dueBy`, only those due on or before that moment (overdue included).
    func openReminders(dueBy: Date? = nil) async -> [TodoItem] {
        let pred = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: dueBy, calendars: nil)
        return await withCheckedContinuation { (c: CheckedContinuation<[TodoItem], Never>) in
            store.fetchReminders(matching: pred) { found in
                let items = (found ?? []).map { r in
                    let comps = r.dueDateComponents
                    return TodoItem(id: r.calendarItemIdentifier, title: r.title ?? "(untitled)",
                                    due: comps.flatMap { Calendar.current.date(from: $0) },
                                    hasTime: comps?.hour != nil, list: r.calendar?.title ?? "")
                }
                c.resume(returning: items.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) })
            }
        }
    }

    /// Titles of reminders marked done between `from` and `to`, oldest first. Read-only.
    func completedReminders(from: Date, to: Date) async -> [String] {
        let pred = store.predicateForCompletedReminders(withCompletionDateStarting: from, ending: to, calendars: nil)
        return await withCheckedContinuation { (c: CheckedContinuation<[String], Never>) in
            store.fetchReminders(matching: pred) { found in
                let done = (found ?? []).sorted { ($0.completionDate ?? .distantPast) < ($1.completionDate ?? .distantPast) }
                c.resume(returning: done.map { $0.title ?? "(untitled)" })
            }
        }
    }

    func completeReminder(id: String) throws -> String {
        guard let r = store.calendarItem(withIdentifier: id) as? EKReminder else {
            throw JarvisError("No reminder with id \(id). List them again to get current ids.")
        }
        r.isCompleted = true
        try store.save(r, commit: true)
        return r.title ?? "(untitled)"
    }

    func reopenReminder(id: String) {
        guard let r = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        r.isCompleted = false
        try? store.save(r, commit: true)
    }

    private func reminderList(named name: String?) -> EKCalendar? {
        guard let name = name?.trimmed.lowercased(), !name.isEmpty else { return nil }
        return store.calendars(for: .reminder).first { $0.title.lowercased() == name }
    }

    // MARK: Calendar

    func addEvent(title: String, start: (date: Date, hasTime: Bool), end: Date?, location: String?,
                  notes: String?, calendar: String?) throws -> EventItem {
        let e = EKEvent(eventStore: store)
        e.title = title
        e.isAllDay = !start.hasTime
        e.startDate = start.date
        e.endDate = end ?? (start.hasTime ? start.date.addingTimeInterval(3600) : start.date)
        if let location, !location.isEmpty { e.location = location }
        if let notes, !notes.isEmpty { e.notes = notes }
        let named = calendar.flatMap { n in
            store.calendars(for: .event).first { $0.title.lowercased() == n.trimmed.lowercased() && $0.allowsContentModifications }
        }
        e.calendar = named ?? store.defaultCalendarForNewEvents
        guard e.calendar != nil else { throw JarvisError("There's no calendar to add to.") }
        if start.hasTime { e.addAlarm(EKAlarm(relativeOffset: -600)) }
        try store.save(e, span: .thisEvent, commit: true)
        return item(e)
    }

    func events(from: Date, to: Date) -> [EventItem] {
        let pred = store.predicateForEvents(withStart: from, end: to, calendars: nil)
        return store.events(matching: pred).sorted { $0.startDate < $1.startDate }.map(item)
    }

    /// Removes an event Jarvis just added (used by Undo in History).
    func removeEvent(id: String) {
        guard let e = store.event(withIdentifier: id) else { return }
        try? store.remove(e, span: .thisEvent, commit: true)
    }

    func removeReminder(id: String) {
        guard let r = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        try? store.remove(r, commit: true)
    }

    private func item(_ e: EKEvent) -> EventItem {
        EventItem(id: e.eventIdentifier ?? "", title: e.title ?? "(untitled)", start: e.startDate, end: e.endDate,
                  allDay: e.isAllDay, calendar: e.calendar?.title ?? "", location: e.location)
    }

    // MARK: Text for Claude

    static func describe(_ todos: [TodoItem]) -> String {
        guard !todos.isEmpty else { return "No open to-dos." }
        return todos.map { t in
            "- [\(t.id)] \(t.title)" + (t.due.map { " · due \(say($0, time: t.hasTime))" } ?? "") + " · \(t.list)"
        }.joined(separator: "\n")
    }

    static func describe(_ events: [EventItem]) -> String {
        guard !events.isEmpty else { return "No events." }
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return events.map { e in
            let when = e.allDay ? "\(say(e.start, time: false)) all day" : "\(say(e.start))–\(f.string(from: e.end))"
            return "- \(when) · \(e.title)" + (e.location.map { " · \($0)" } ?? "") + " · \(e.calendar)"
        }.joined(separator: "\n")
    }

    // MARK: Apple Mail (read-only, only if Mail is already open)

    static var mailInBrief: Bool { UserDefaults.standard.object(forKey: "briefMail") as? Bool ?? true }

    /// Unread inbox messages from the last day. Never opens Mail, never marks anything read.
    func unreadMail(limit: Int = 25) async -> [MailItem] {
        guard Self.mailInBrief,
              NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == "com.apple.mail" }) else { return [] }
        let script = """
        set out to ""
        set cutoff to (current date) - (1 * days)
        tell application "Mail"
            set msgs to (messages of inbox whose read status is false and date received > cutoff)
            set n to 0
            repeat with m in msgs
                set n to n + 1
                if n > \(limit) then exit repeat
                set c to ""
                try
                    set c to content of m
                    if (length of c) > 300 then set c to text 1 thru 300 of c
                end try
                set out to out & (sender of m) & "\\u001F" & (subject of m) & "\\u001F" & c & "\\u001E"
            end repeat
        end tell
        return out
        """.replacingOccurrences(of: "\\u001F", with: "\u{1F}").replacingOccurrences(of: "\\u001E", with: "\u{1E}")
        return await Task.detached {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = Pipe()
            guard (try? p.run()) != nil else { return [] }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else { return [] }
            let text = String(decoding: data, as: UTF8.self)
            return text.split(separator: "\u{1E}").compactMap { rec in
                let f = rec.split(separator: "\u{1F}", omittingEmptySubsequences: false).map { String($0).trimmed }
                guard f.count >= 2 else { return nil }
                return MailItem(sender: f[0], subject: f[1],
                                snippet: (f.count > 2 ? f[2] : "").replacingOccurrences(of: "\n", with: " "))
            }
        }.value
    }

    // MARK: Morning brief

    /// A short spoken brief: today's calendar, to-dos due today or overdue, the mail that matters, and routines.
    func morningBrief(routines: [(String, Date)]) async -> String {
        let name = JarvisVoice.userName
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let endOfDay = cal.date(byAdding: .day, value: 1, to: start)!
        let events = calendarAllowed ? self.events(from: Date(), to: endOfDay).filter { !$0.allDay || cal.isDateInToday($0.start) } : []
        let todos = remindersAllowed ? await openReminders(dueBy: endOfDay) : []
        let mail = await unreadMail()

        let f = DateFormatter()
        f.dateFormat = "h:mm"
        var facts = "Now: \(Self.say(Date())).\n"
        facts += "Calendar today:\n" + (calendarAllowed ? Self.describe(events) : "(no access)") + "\n"
        facts += "To-dos due today or overdue:\n" + (remindersAllowed ? Self.describe(todos) : "(no access)") + "\n"
        facts += "\(Brand.name) routines today: " + (routines.isEmpty ? "none" : routines.map { "\($0.0) at \(f.string(from: $0.1))" }.joined(separator: ", ")) + "\n"
        facts += "Unread mail from the last day (\(mail.count)):\n"
        facts += mail.isEmpty ? "none, or Mail isn't open\n" : mail.map { "- From \($0.sender): \($0.subject) — \($0.snippet.clipped(200))" }.joined(separator: "\n")

        // Nothing at all: keep the old simple greeting and skip the API call.
        if events.isEmpty && todos.isEmpty && mail.isEmpty && routines.isEmpty {
            return "Good morning\(name.isEmpty ? "" : ", " + name). Nothing on the calendar today."
        }
        let system = """
        You are \(Brand.name), a calm, composed personal assistant with a light dry wit, speaking a morning brief aloud to \(name.isEmpty ? "the user" : name).
        Write 3 to 6 short spoken sentences, no lists, no Markdown, no emoji. Start with "Good morning\(name.isEmpty ? "" : ", " + name)."
        Order: the first event and anything time-critical; how many other events; to-dos due today and anything overdue (name at most three);
        then only the mail that matters: messages from real people that need a reply or a decision, or are time-sensitive. Ignore newsletters,
        promotions, receipts, notifications and automated mail; if none matter, say the inbox can wait. Mention routines only if there are any.
        Use times like "ten thirty". Never invent anything not in the facts.
        """
        if let text = try? await Claude.complete(system: system, user: facts, maxTokens: 600) { return text }
        // Offline or no key: a plain brief from the facts.
        var s = "Good morning\(name.isEmpty ? "" : ", " + name)."
        if let first = events.first {
            s += first.allDay ? " Today: \(first.title)." : " First up, \(first.title) at \(f.string(from: first.start))."
            if events.count > 1 { s += " \(events.count - 1) more on the calendar." }
        }
        if !todos.isEmpty { s += " \(todos.count) to-do\(todos.count == 1 ? "" : "s") due, starting with \(todos[0].title)." }
        if !mail.isEmpty { s += " \(mail.count) unread email\(mail.count == 1 ? "" : "s")." }
        return s
    }
}
