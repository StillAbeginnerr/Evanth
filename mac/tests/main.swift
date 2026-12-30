// Tests for the mic's end-of-speech logic (sources/Endpoint.swift). Run with ./test.sh.
// XCTest needs full Xcode, so this is a tiny standalone runner.
import Foundation

var failures = 0
var count = 0

func check(_ cond: @autoclosure () -> Bool, _ name: String, file: StaticString = #file, line: UInt = #line) {
    count += 1
    if cond() { return }
    failures += 1
    print("FAIL \(name)  (\(file):\(line))")
}

func eq<T: Equatable>(_ a: T, _ b: T, _ name: String, file: StaticString = #file, line: UInt = #line) {
    check(a == b, "\(name): got \(a), expected \(b)", file: file, line: line)
}

let t0 = Date(timeIntervalSinceReferenceDate: 0)
func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

/// Simulates a run: talking produces loud levels every 0.1 s, silence produces room noise.
/// Returns the first non-keepListening decision and when it happened.
func simulate(_ state: inout EndpointState, from: TimeInterval, to: TimeInterval, loud: Bool, noise: Float = 0.02)
    -> (EndpointDecision, TimeInterval)? {
    var t = from
    while t < to {
        state.level(loud ? 0.5 : noise, at: at(t))
        let d = state.decide(at: at(t))
        if d != .keepListening { return (d, t) }
        t += 0.1
    }
    return nil
}

// MARK: Unfinished sentences

check(EndpointPolicy.soundsUnfinished("Send the report to"), "trailing preposition")
check(EndpointPolicy.soundsUnfinished("Book a table and"), "trailing conjunction")
check(EndpointPolicy.soundsUnfinished("Remind me about the,"), "trailing comma")
check(EndpointPolicy.soundsUnfinished("Open, um"), "filler word")
check(EndpointPolicy.soundsUnfinished("What's the weather in"), "trailing 'in'")
check(EndpointPolicy.soundsUnfinished("Send it to John AND"), "case-insensitive")
check(!EndpointPolicy.soundsUnfinished("Open Mail"), "complete command")
check(!EndpointPolicy.soundsUnfinished("What time is it?"), "question mark")
check(!EndpointPolicy.soundsUnfinished("Tell me about the."), "a period closes it even after 'the'")
check(!EndpointPolicy.soundsUnfinished(""), "empty")
check(!EndpointPolicy.soundsUnfinished("   "), "spaces")
check(!EndpointPolicy.soundsUnfinished("Plan my day"), "'day' is not dangling")

// MARK: Pause lengths

let p = EndpointPolicy()
eq(p.pause(after: "Summarise my unread email from today"), 2.2, "full sentence uses base pause")
eq(p.pause(after: "Open Mail"), 3.0, "short request gets extra time")
eq(p.pause(after: "Send the summary to"), 3.5, "unfinished gets the most time")
check(p.pause(after: "anything") > 1.6, "never as short as the old 1.6 s")

// MARK: Waiting for the first word

do {
    var s = EndpointState(now: t0)
    eq(s.decide(at: at(5)), .keepListening, "still waiting at 5 s with nothing said")
    eq(s.decide(at: at(8.5)), .end(unfinished: false), "gives up after 8 s of nothing")
}

// MARK: A finished sentence ends after the pause

do {
    var s = EndpointState(now: t0)
    _ = simulate(&s, from: 0, to: 2, loud: true)
    s.heard("Summarise my unread email from today", at: at(2))
    let r = simulate(&s, from: 2, to: 10, loud: false)
    eq(r?.0, .end(unfinished: false), "ends and sends")
    check((r?.1 ?? 0) > 4.1 && (r?.1 ?? 99) < 4.6, "ends about 2.2 s after the last word (got \(r?.1 ?? -1))")
}

// MARK: Thinking out loud keeps it open

do {
    var s = EndpointState(now: t0)
    s.heard("Draft an email to Sam about the launch", at: at(1))
    // Silent 1.8 s (would have ended under the old 1.6 s rule), then talking again before new words arrive.
    check(simulate(&s, from: 1, to: 2.8, loud: false) == nil, "a 1.8 s pause doesn't end it")
    check(simulate(&s, from: 2.8, to: 6, loud: true) == nil, "sound with no new words yet keeps it open")
    s.heard("Draft an email to Sam about the launch and ask for the deck by Friday", at: at(6))
    let r = simulate(&s, from: 6, to: 12, loud: false)
    eq(r?.0, .end(unfinished: false), "then ends normally")
}

// MARK: Trailing off: nudge once, then stop without sending

do {
    var s = EndpointState(now: t0)
    s.heard("Send the report to", at: at(1))
    let first = simulate(&s, from: 1, to: 10, loud: false)
    eq(first?.0, .nudge, "unfinished pause nudges first")
    check((first?.1 ?? 0) > 4.4, "nudge comes after the longer unfinished pause (got \(first?.1 ?? -1))")
    let second = simulate(&s, from: first!.1 + 0.1, to: 20, loud: false)
    eq(second?.0, .end(unfinished: true), "still nothing: ends but marks it unfinished (not sent)")
}

do {
    var s = EndpointState(now: t0)
    s.heard("Send the report to", at: at(1))
    let first = simulate(&s, from: 1, to: 10, loud: false)
    eq(first?.0, .nudge, "nudges")
    s.heard("Send the report to Priya", at: at(first!.1 + 1))
    let r = simulate(&s, from: first!.1 + 1, to: 20, loud: false)
    eq(r?.0, .end(unfinished: false), "finishing the sentence after the nudge sends it")
}

do {
    var s = EndpointState(now: t0)
    s.heard("Add milk and", at: at(1))
    _ = simulate(&s, from: 1, to: 10, loud: false)  // nudge
    s.heard("Add milk and eggs and", at: at(9))
    let r = simulate(&s, from: 9, to: 20, loud: false)
    eq(r?.0, .nudge, "new words re-arm the nudge")
}

// MARK: Background noise

do {
    var s = EndpointState(now: t0)
    s.heard("Open Safari", at: at(1))
    // A fan: steady level 0.06, below the speech threshold.
    let r = simulate(&s, from: 1, to: 10, loud: false, noise: 0.06)
    eq(r?.0, .end(unfinished: false), "steady fan noise doesn't keep it open")
}

do {
    var s = EndpointState(now: t0)
    s.heard("Play some music", at: at(1))
    // Loud noise that never becomes words: stops at the 15 s cap.
    let r = simulate(&s, from: 1, to: 30, loud: true)
    eq(r?.0, .end(unfinished: false), "endless noise ends")
    check((r?.1 ?? 0) > 15.9 && (r?.1 ?? 99) < 16.3, "at 15 s after the last word (got \(r?.1 ?? -1))")
}

do {
    var f = NoiseFloor()
    for _ in 0..<2000 { f.add(0.02) }  // quiet room
    for _ in 0..<5000 { f.add(0.5) }   // two minutes of talking
    check(f.value < 0.05, "talking doesn't raise the noise floor (got \(f.value))")
    check(f.isSpeech(0.3), "normal speech still counts as speech after talking a long time")
    check(!f.isSpeech(0.05), "room noise isn't speech")
    var loud = NoiseFloor()
    for _ in 0..<5000 { loud.add(loud.value * 1.5) }  // gradually louder room
    check(loud.value > 0.1, "the floor adapts upward in a gradually noisier room (got \(loud.value))")
}

// MARK: Repeated words and limits

do {
    var s = EndpointState(now: t0)
    s.heard("Open Notes", at: at(1))
    s.heard("Open Notes", at: at(3))  // same partial again isn't new speech
    eq(s.lastWordAt, at(1), "a repeated partial doesn't count as new words")
    s.heard("", at: at(3))
    eq(s.text, "Open Notes", "an empty partial doesn't wipe the text")
}

do {
    var s = EndpointState(now: t0)
    var t: TimeInterval = 0
    var words = ""
    var result: EndpointDecision = .keepListening
    while t < 200 {
        words += " word"
        s.heard(words, at: at(t))
        result = s.decide(at: at(t))
        if result != .keepListening { break }
        t += 1
    }
    check(t > 179 && t < 182, "a nonstop ramble stops at 3 minutes (got \(t))")
}

do {
    var custom = EndpointPolicy()
    custom.basePause = 4
    var s = EndpointState(policy: custom, now: t0)
    s.heard("Summarise my unread email from today", at: at(0))
    check(simulate(&s, from: 0, to: 3.9, loud: false) == nil, "pauseSeconds setting lengthens the pause")
}

// MARK: Recognizer restarts

do {
    var g = SegmentGuard()
    check(g.shouldRestart(heardWords: true, lasted: 0.5), "restart after a segment that heard words")
    check(g.shouldRestart(heardWords: false, lasted: 40), "restart after a long quiet segment")
    check(g.shouldRestart(heardWords: false, lasted: 0.1), "1st quick failure: retry")
    check(g.shouldRestart(heardWords: false, lasted: 0.1), "2nd quick failure: retry")
    check(!g.shouldRestart(heardWords: false, lasted: 0.1), "3rd quick failure in a row: stop instead of looping")
    var h = SegmentGuard()
    _ = h.shouldRestart(heardWords: false, lasted: 0.1)
    _ = h.shouldRestart(heardWords: false, lasted: 0.1)
    check(h.shouldRestart(heardWords: true, lasted: 0.1), "a good segment resets the count")
    check(h.shouldRestart(heardWords: false, lasted: 0.1), "so a later quick failure retries again")
}

eq(joinTranscript("Send the report", "to Priya"), "Send the report to Priya", "joins segments")
eq(joinTranscript("", "Hello"), "Hello", "no leading space")
eq(joinTranscript("Hello ", ""), "Hello", "no trailing space")

// MARK: Models

do {
    let suite = "jarvis-tests-\(UUID().uuidString)"
    let d = UserDefaults(suiteName: suite)!
    defer { d.removePersistentDomain(forName: suite) }
    let c = ModelCatalog(defaults: d)

    eq(c.current.id, "claude-haiku-5-5", "default model is Haiku 5.5")
    eq(c.current.priceIn, 0.10, "default input price")
    eq(c.all.map(\.id), ["claude-haiku-5-5", "claude-sonnet-5-5", "claude-opus-5-5", "claude-fable-5-2"], "built-in list")
    eq(ModelCatalog.builtIn.first { $0.id == "claude-opus-5-5" }?.priceOut, 20, "Opus 5.5 output price")

    c.select("claude-sonnet-5-5")
    eq(c.current.name, "Claude Sonnet 5.5", "selecting a built-in model")
    c.select("not-in-the-list")
    eq(c.current.id, "claude-sonnet-5-5", "selecting an unknown model is ignored")

    eq(c.add(id: "  claude-opus-5 ", name: "", priceIn: 5, priceOut: 25), nil, "adding a custom model")
    let added = c.all.last
    eq(added?.id, "claude-opus-5", "ID is trimmed")
    eq(added?.name, "claude-opus-5", "name defaults to the ID")
    eq(added?.custom, true, "marked custom")
    eq(ModelCatalog(defaults: d).custom.count, 1, "custom models persist")
    c.select("claude-opus-5")
    eq(c.current.priceIn, 5, "custom prices are used for cost")

    check(c.add(id: "claude-opus-5", name: "x") != nil, "duplicate custom ID rejected")
    check(c.add(id: "claude-haiku-5-5", name: "x") != nil, "can't re-add a built-in")
    check(c.add(id: "", name: "x") != nil, "empty ID rejected")
    check(c.add(id: "claude opus", name: "x") != nil, "ID with a space rejected")
    check(c.add(id: "claude-x", name: "x", priceIn: -1) != nil, "negative price rejected")
    eq(c.add(id: "us.anthropic.claude-sonnet-4-6", name: "Bedrock-style"), nil, "dots allowed in IDs")
    eq(c.add(id: "claude-opus-4-5@20251101", name: "Vertex-style"), nil, "@ allowed in IDs")

    c.remove("claude-opus-5")
    eq(c.current.id, "claude-haiku-5-5", "removing the model in use falls back to the default")
    check(!c.all.contains { $0.id == "claude-opus-5" }, "removed")
    c.remove("claude-sonnet-5-5")
    check(c.all.contains { $0.id == "claude-sonnet-5-5" }, "built-in models can't be removed")

    d.set("left-over-id", forKey: ModelCatalog.selectedKey)
    eq(c.current.id, "claude-haiku-5-5", "a saved ID that no longer exists falls back to the default")

    d.set(Data("not json".utf8), forKey: ModelCatalog.customKey)
    eq(c.custom.count, 0, "corrupt saved list doesn't crash")

    eq(ModelOption(id: "a", name: "A", priceIn: 2, priceOut: 10).label, "A · $2 / $10", "label with whole prices")
    eq(ModelOption(id: "a", name: "A", priceIn: 0.1, priceOut: 0.5).label, "A · $0.10 / $0.50", "label with cents")
    eq(ModelOption(id: "a", name: "A", priceIn: 0, priceOut: 0).label, "A", "label without prices")
}

// MARK: Claude Code usage limits (ClaudeLimit.swift)

do {
    check(ClaudeLimit.isLimit("Claude Code didn't finish: You've hit your 5-hour limit · resets 12:50am (Asia/Kolkata)"), "5-hour limit")
    check(ClaudeLimit.isLimit("Claude AI usage limit reached|1765536600"), "older usage-limit format")
    check(ClaudeLimit.isLimit("API Error: 429 rate limit exceeded"), "rate limit")
    check(!ClaudeLimit.isLimit("Claude Code reached its $5 usage cap before finishing."), "own budget cap is not a limit")
    check(!ClaudeLimit.isLimit("Claude Code didn't finish: file not found"), "other errors")

    let utc = TimeZone(identifier: "UTC")!
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = utc
    let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 22, minute: 0))!
    func parts(_ d: Date?, _ zone: TimeZone = utc) -> [Int] {
        guard let d else { return [] }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        let x = c.dateComponents([.month, .day, .hour, .minute], from: d)
        return [x.month ?? 0, x.day ?? 0, x.hour ?? 0, x.minute ?? 0]
    }
    eq(ClaudeLimit.resetTime(in: "usage limit reached|1765536600", now: now), Date(timeIntervalSince1970: 1_765_536_600), "epoch")
    eq(parts(ClaudeLimit.resetTime(in: "You've hit your limit · resets 12:50am", now: now, zone: utc)), [12, 13, 0, 50], "next 12:50am is tomorrow")
    eq(parts(ClaudeLimit.resetTime(in: "limit · resets 11pm", now: now, zone: utc)), [12, 12, 23, 0], "later today")
    let kolkata = TimeZone(identifier: "Asia/Kolkata")!
    eq(parts(ClaudeLimit.resetTime(in: "limit · resets 4am (Asia/Kolkata)", now: now, zone: utc), kolkata), [12, 13, 4, 0], "zone from the message")
    eq(parts(ClaudeLimit.resetTime(in: "weekly limit · resets Dec 15, 9am", now: now, zone: utc)), [12, 15, 9, 0], "with a date")
    eq(parts(ClaudeLimit.resetTime(in: "weekly limit · resets Jan 2, 9:30am", now: now, zone: utc)), [1, 2, 9, 30], "date rolls into next year")
    check(ClaudeLimit.resetTime(in: "You've hit your limit", now: now) == nil, "no time shown")
    check(ClaudeLimit.resetTime(in: "limit · resets in 5", now: now) == nil, "a bare number isn't a time")
}

print(failures == 0 ? "All \(count) checks passed." : "\(failures) of \(count) checks failed.")
exit(failures == 0 ? 0 : 1)
