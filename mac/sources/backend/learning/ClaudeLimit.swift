// Reading Claude Code's usage-limit message: is it a limit, and when does it reset. Pure logic, tested.
import Foundation

enum ClaudeLimit {
    /// True when Claude Code stopped because of a usage or rate limit (not Jarvis's own budget cap).
    static func isLimit(_ text: String) -> Bool {
        let t = text.lowercased()
        guard t.contains("limit"), !t.contains("usage cap") else { return false }
        return ["usage limit", "rate limit", "rate_limit", "hit your", "limit reached", "resets"].contains { t.contains($0) }
    }

    /// The reset time shown in the message, if any: "…limit reached|1765536600", "resets 12:50am (Asia/Kolkata)",
    /// "resets 3pm" or "resets Dec 15, 9am". Without a zone in the message, `zone` is used.
    static func resetTime(in text: String, now: Date = Date(), zone: TimeZone = .current) -> Date? {
        if let m = match(#"\|\s*(\d{9,11})\b"#, text), let s = Double(m[1]) { return Date(timeIntervalSince1970: s) }
        let pattern = #"resets?\s+(?:at\s+)?(?:([a-z]{3,9})\.?\s+(\d{1,2}),?\s+(?:at\s+)?)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?"#
        guard let m = match(pattern, text), var hour = Int(m[3]) else { return nil }
        let minute = Int(m[4]) ?? 0
        let half = m[5].lowercased()
        guard !half.isEmpty || !m[4].isEmpty else { return nil }   // a bare number isn't a time
        if half == "pm" && hour < 12 { hour += 12 }
        if half == "am" && hour == 12 { hour = 0 }
        guard hour < 24, minute < 60 else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = match(#"\(([A-Za-z_]+(?:/[A-Za-z_+\-]+)+|UTC)\)"#, text).flatMap { TimeZone(identifier: $0[1]) } ?? zone
        if !m[1].isEmpty, let day = Int(m[2]), let month = monthNumber(m[1]) {
            let year = cal.component(.year, from: now)
            let c = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
            guard let d = cal.date(from: c) else { return nil }
            if d > now { return d }
            return cal.date(byAdding: .year, value: 1, to: d)
        }
        return cal.nextDate(after: now, matching: DateComponents(hour: hour, minute: minute, second: 0),
                            matchingPolicy: .nextTime)
    }

    private static func monthNumber(_ name: String) -> Int? {
        let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        return names.firstIndex(of: String(name.lowercased().prefix(3))).map { $0 + 1 }
    }

    /// The first match's groups (empty string for a group that didn't take part).
    private static func match(_ pattern: String, _ text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
    }
}
