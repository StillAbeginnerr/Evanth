// Morning Briefing: a greeting, then three short plain-language paragraphs.
//   Yesterday: what you did and what Jarvis did for you the day before (past conversations and actions).
//   Today:     today's calendar and the reminders due today, told as a plan.
//   Achieved:  what got finished since yesterday (done reminders, routine runs, finished jobs).
// Shown as a Mac notification at a set time (default 08:00), copied as the Daily report from the menus, and served
// to the iPhone at /api/briefing. Read-only: it only reads Reminders, Calendar and Jarvis's own history.
import AppKit

struct Briefing: Sendable {
    let date: Date
    let eventCount: Int
    let reminderCount: Int
    let calendarAllowed: Bool
    let remindersAllowed: Bool
    let yesterday: [String]
    let today: [String]
    let achieved: [String]

    /// One paragraph: a title and 2 to 4 short sentences.
    struct Section: Sendable {
        let title: String
        let sentences: [String]
        var paragraph: String { sentences.joined(separator: " ") }
    }

    // MARK: Gathering

    /// Pass `ask: true` only when the user asked for it, so a scheduled run never shows a permission prompt.
    @MainActor
    static func gather(ask: Bool = false, now: Date = Date()) async -> Briefing {
        let today = Today.shared
        let cal = Calendar.current
        let start = cal.startOfDay(for: now)
        let end = cal.date(byAdding: .day, value: 1, to: start)!
        let yesterdayStart = cal.date(byAdding: .day, value: -1, to: start)!
        let calOK = ask ? await today.requestCalendar() : today.calendarAllowed
        let remOK = ask ? await today.requestReminders() : today.remindersAllowed

        let events = calOK ? sortEvents(today.events(from: start, to: end)) : []
        let todos = remOK ? await today.openReminders(dueBy: end) : []
        let (due, late) = split(todos, now: now)
        let doneReminders = remOK ? await today.completedReminders(from: yesterdayStart, to: now) : []

        // Past conversations and actions, through the same search Jarvis uses ("" matches everything), last 2 days.
        let store = Store.shared
        let recent = store.historyMatches("", days: 2)
        let yesterdayHits = recent.filter { $0.date >= yesterdayStart && $0.date < start }
        let sinceYesterday = recent.filter { $0.date >= yesterdayStart }
        let runs = store.routineRuns.filter { $0.finished >= yesterdayStart }

        return Briefing(date: now, eventCount: events.count, reminderCount: due.count,
                        calendarAllowed: calOK, remindersAllowed: remOK,
                        yesterday: yesterdayLines(yesterdayHits,
                                                  routineRuns: store.routineRuns.filter { $0.finished >= yesterdayStart && $0.finished < start }.count),
                        today: todayLines(events: events, due: due, overdue: late, calendarAllowed: calOK, remindersAllowed: remOK),
                        achieved: achievedLines(doneReminders: doneReminders, remindersAllowed: remOK,
                                                actions: sinceYesterday.filter { $0.kind == .action }, runs: runs))
    }

    /// All-day events first, then by start time.
    static func sortEvents(_ e: [EventItem]) -> [EventItem] {
        e.sorted { a, b in a.allDay != b.allDay ? a.allDay : a.start < b.start }
    }

    /// Overdue: due on an earlier day, or a timed reminder whose time has passed. Each list soonest first.
    static func split(_ todos: [TodoItem], now: Date) -> (due: [TodoItem], overdue: [TodoItem]) {
        let start = Calendar.current.startOfDay(for: now)
        var due: [TodoItem] = [], late: [TodoItem] = []
        for t in todos {
            guard let d = t.due else { continue }
            if d < start || (t.hasTime && d < now) { late.append(t) } else { due.append(t) }
        }
        return (due.sorted(by: order), late.sorted(by: order))
    }

    /// Soonest first; on the same day, timed reminders before untimed ones; undated last.
    static func order(_ a: TodoItem, _ b: TodoItem) -> Bool {
        guard let da = a.due else { return false }
        guard let db = b.due else { return true }
        if Calendar.current.isDate(da, inSameDayAs: db), a.hasTime != b.hasTime { return a.hasTime }
        return da < db
    }

    // MARK: Words helpers

    static func n(_ c: Int, _ word: String) -> String { "\(c == 1 ? "one" : "\(c)") \(word)\(c == 1 ? "" : "s")" }

    static func times(_ c: Int) -> String { c == 1 ? "once" : c == 2 ? "twice" : "\(c) times" }

    /// "a", "a and b", "a, b and c".
    static func list(_ items: [String]) -> String {
        guard items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + items.last!
    }

    static func quote(_ s: String) -> String { "“\(s.trimmed.clipped(60))”" }

    static func time(_ d: Date) -> String {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f.string(from: d)
    }

    static func longDay(_ d: Date) -> String {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEEE d MMMM yyyy")
        return f.string(from: d)
    }

    // MARK: Yesterday

    /// What you asked and what Jarvis did for you yesterday, in everyday words. 2 to 3 sentences.
    static func yesterdayLines(_ hits: [Store.HistoryMatch], routineRuns: Int) -> [String] {
        var out: [String] = []
        let questions = hits.filter { $0.kind == .question }
        if questions.isEmpty {
            out.append("Yesterday was quiet: you didn't ask \(Brand.name) anything.")
        } else {
            var apps: [String: Int] = [:]
            for q in questions where !q.app.trimmed.isEmpty && q.app != "No app" { apps[q.app, default: 0] += 1 }
            let top = apps.sorted { $0.value > $1.value }.prefix(2).map(\.key)
            out.append("Yesterday you asked \(Brand.name) \(n(questions.count, "question"))"
                       + (top.isEmpty ? "." : ", mostly while using \(list(top))."))
        }

        let done = describeActions(hits.filter { $0.kind == .action })
        out.append(done.isEmpty ? "\(Brand.name) didn't need to change anything for you."
                                : "Along the way, \(Brand.name) " + list(Array(done.prefix(3))) + ".")
        if routineRuns > 0 { out.append("Your routines also ran \(times(routineRuns)) on their own.") }
        return out
    }

    /// Turns logged actions into short plain phrases, most frequent first ("added 2 reminders", "looked at your screen once").
    static func describeActions(_ actions: [Store.HistoryMatch]) -> [String] {
        var counts: [String: Int] = [:]
        func bump(_ k: String) { counts[k, default: 0] += 1 }
        for a in actions {
            switch a.icon {
            case "☑︎" where a.text.hasPrefix("Added to Reminders"): bump("reminderAdded")
            case "☑︎": bump("reminderDone")
            case "📅": bump("event")
            case "🧠": bump("memory")
            case "📷": bump("screen")
            case "📋", "✨": bump("writing")
            case "⌨︎", "🔐", "🧑‍💻", "🖱": bump("mac")
            case "📶": bump("internet")
            case "📱": bump("phone")
            case "🔔": bump("notify")
            default: break
            }
        }
        let words: [(String, (Int) -> String)] = [
            ("mac", { "took care of \(n($0, "task")) on your Mac" }),
            ("reminderAdded", { "added \(n($0, "reminder"))" }),
            ("event", { "put \(n($0, "event")) on your calendar" }),
            ("reminderDone", { "ticked off \(n($0, "reminder"))" }),
            ("writing", { "helped with your writing \(times($0))" }),
            ("screen", { "looked at your screen \(times($0))" }),
            ("phone", { "answered \(n($0, "question")) from your iPhone" }),
            ("memory", { "remembered \(n($0, "new thing"))" }),
            ("internet", { "checked your internet \(times($0))" }),
            ("notify", { "sent you \(n($0, "heads-up"))" }),
        ]
        var phrases: [(count: Int, text: String)] = []
        for (key, phrase) in words {
            if let c = counts[key] { phrases.append((c, phrase(c))) }
        }
        return phrases.sorted { $0.count > $1.count }.map { $0.text }
    }

    // MARK: Today

    /// Today's calendar and reminders as a plan. 2 to 4 sentences.
    static func todayLines(events: [EventItem], due: [TodoItem], overdue: [TodoItem],
                           calendarAllowed: Bool, remindersAllowed: Bool) -> [String] {
        func at(_ e: EventItem) -> String { quote(e.title) + (e.allDay ? " (all day)" : " at \(time(e.start))") }
        var out: [String] = []
        if !calendarAllowed {
            out.append("\(Brand.name) can't see your calendar yet, so check it yourself today.")
        } else if events.isEmpty {
            out.append("Your calendar is clear today.")
        } else if events.count == 1 {
            out.append("You have one thing on your calendar: \(at(events[0])).")
        } else {
            out.append("You have \(events.count) things on your calendar, starting with \(at(events[0])).")
            out.append(events.count == 2 ? "After that comes \(at(events[1]))." : "Last up is \(at(events[events.count - 1])).")
        }
        if !remindersAllowed {
            out.append("\(Brand.name) can't see your reminders yet.")
        } else if due.isEmpty {
            out.append("No reminders are due today.")
        } else if due.count == 1 {
            out.append("Remember to fit in \(quote(due[0].title))" + (due[0].hasTime ? " by \(time(due[0].due!))." : "."))
        } else {
            out.append("Plan time for \(due.count) reminders, including " + list(due.prefix(2).map { quote($0.title) }) + ".")
        }
        if remindersAllowed, !overdue.isEmpty {
            out.append(overdue.count == 1 ? "One reminder from earlier is still waiting: \(quote(overdue[0].title))."
                                          : "\(overdue.count) reminders from earlier are still waiting.")
        }
        return Array(out.prefix(4))
    }

    // MARK: Achieved

    /// What got finished since the start of yesterday. 2 to 4 sentences.
    static func achievedLines(doneReminders: [String], remindersAllowed: Bool,
                              actions: [Store.HistoryMatch], runs: [RoutineRun]) -> [String] {
        var out: [String] = []
        // Reminders: from Reminders when Jarvis can read it, otherwise from the ones Jarvis marked done itself.
        let done = remindersAllowed ? doneReminders
            : actions.filter { $0.icon == "☑︎" && $0.text.hasPrefix("Marked done in Reminders: ") }
                     .map { String($0.text.dropFirst("Marked done in Reminders: ".count)) }
        if done.count == 1 {
            out.append("You finished \(quote(done[0])).")
        } else if done.count > 1 {
            out.append("You finished \(done.count) reminders, including " + list(done.suffix(2).map(quote)) + ".")
        }

        let clean = runs.filter { !$0.needsAttention }
        if !clean.isEmpty {
            let names = Array(Set(clean.map(\.name))).sorted().prefix(2)
            out.append("Your routines finished \(times(clean.count)) without needing you, including \(list(names.map(quote))).")
        }
        let needYou = runs.count - clean.count
        if needYou > 0 { out.append(needYou == 1 ? "One routine run needs a quick look from you." : "\(needYou) routine runs need a quick look from you.") }

        let jobs = actions.filter { $0.icon == "🧵" && $0.text.hasPrefix("Background task finished") }.count
        let updates = actions.filter { $0.icon == "⬆️" }.count
        var extra: [String] = []
        if jobs > 0 { extra.append("finished \(n(jobs, "longer job")) in the background") }
        if updates > 0 { extra.append("improved itself \(times(updates))") }
        if !extra.isEmpty { out.append("\(Brand.name) also " + list(extra) + ".") }

        if out.isEmpty {
            return ["Nothing is marked as finished since yesterday.", "Today is a fresh start."]
        }
        if out.count == 1 { out.append("Good progress.") }
        return Array(out.prefix(4))
    }

    // MARK: Words

    var greeting: String {
        let h = Calendar.current.component(.hour, from: date)
        let part = h < 12 ? "morning" : h < 17 ? "afternoon" : "evening"
        let name = JarvisVoice.userName
        return "Good \(part)" + (name.isEmpty ? "" : ", \(name)")
    }

    /// The line under the greeting.
    var summary: String {
        let parts = [calendarAllowed && eventCount > 0 ? Self.n(eventCount, "event") : nil,
                     remindersAllowed && reminderCount > 0 ? Self.n(reminderCount, "reminder") : nil].compactMap { $0 }
        return parts.isEmpty ? "Nothing is planned for today." : "You have \(Self.list(parts)) today."
    }

    var headline: String { "\(greeting). \(summary)" }

    var sections: [Section] {
        [Section(title: "Yesterday", sentences: yesterday),
         Section(title: "Today", sentences: today),
         Section(title: "Achieved", sentences: achieved)]
    }

    // MARK: Text

    /// Plain text: the greeting and summary, then Yesterday, Today and Achieved, each a short paragraph.
    var text: String {
        var lines = [headline, ""]
        for s in sections {
            lines.append(s.title.uppercased())
            lines.append(s.paragraph)
            lines.append("")
        }
        return lines.joined(separator: "\n").trimmed
    }

    /// The Daily report: a dated heading, then the same content as `text`.
    var report: String { "Daily report · \(Self.longDay(date))\n\n" + text }

    // MARK: JSON for the iPhone

    var json: [String: Any] {
        [
            "date": ISO8601DateFormatter().string(from: date),
            "greeting": greeting,
            "summary": summary,
            "headline": headline,
            "sections": sections.map { s in
                ["title": s.title, "summary": s.paragraph, "rows": [[String: Any]]()] as [String: Any]
            },
            "report": report,
            "calendarAllowed": calendarAllowed,
            "remindersAllowed": remindersAllowed,
        ]
    }

    // MARK: Request matching

    /// "briefing", "morning briefing", "my briefing", "brief me" (typed in the panel).
    static func isRequest(_ q: String) -> Bool {
        let s = q.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        return ["briefing", "morning briefing", "my briefing", "my morning briefing", "show my briefing",
                "show me my briefing", "show my morning briefing", "brief me", "daily briefing"].contains(s)
    }
}

// MARK: - Daily report

enum DailyReport {
    /// Copies the Daily report as plain text to the clipboard and confirms with a notification.
    /// Read-only: it never asks for access and sends nothing.
    static func copy() {
        Task { @MainActor in
            let text = await Briefing.gather().report
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            Mac.notify("Daily report copied", "Paste it anywhere. Nothing was sent.")
        }
    }
}

// MARK: - Schedule

/// Once a day at the set time (or the first minute the Mac is awake after it), a Mac notification with the briefing.
@MainActor
final class BriefingScheduler {
    static let shared = BriefingScheduler()
    private var timer: Timer?

    nonisolated static let timeKey = "briefingTime", onKey = "briefingOn", lastKey = "briefingDay"
    static var on: Bool { UserDefaults.standard.object(forKey: onKey) as? Bool ?? true }
    /// Minutes after midnight, local time. Default 08:00.
    static var minutes: Int { UserDefaults.standard.object(forKey: timeKey) as? Int ?? 8 * 60 }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated { BriefingScheduler.shared.tick() }
        }
        tick()
    }

    private func tick() {
        let d = UserDefaults.standard
        let now = Date()
        let cal = Calendar.current
        let today = cal.startOfDay(for: now).timeIntervalSince1970
        let mins = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        guard Self.on, mins >= Self.minutes, d.double(forKey: Self.lastKey) != today else { return }
        d.set(today, forKey: Self.lastKey)
        Task {
            let b = await Briefing.gather()
            let body = b.text.split(separator: "\n", omittingEmptySubsequences: false).dropFirst(2).joined(separator: "\n")
            Mac.notify(b.headline, body)
        }
    }
}
