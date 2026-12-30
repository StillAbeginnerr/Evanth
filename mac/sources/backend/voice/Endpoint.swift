// Deciding when a spoken request is over. Pure logic, no audio or timers, so it can be tested
// (see tests/ and test.sh). Voice.swift drives it from the microphone and the speech recognizer.
import Foundation

/// What to do at a moment while listening.
enum EndpointDecision: Equatable {
    case keepListening
    /// You paused mid-sentence: play a soft "go on?" cue once and keep listening.
    case nudge
    /// Stop. `unfinished` is true if the last words sounded mid-sentence (don't auto-send).
    case end(unfinished: Bool)
}

struct EndpointPolicy {
    /// Seconds of quiet allowed after a finished-sounding sentence.
    var basePause: TimeInterval = 2.2
    /// Extra seconds after a sentence that trails off ("…and", "send it to").
    var unfinishedExtra: TimeInterval = 1.3
    /// Extra seconds after a very short request (one or two words).
    var shortExtra: TimeInterval = 0.8
    /// How long to wait for the first word.
    var firstWordWait: TimeInterval = 8
    /// Stop if sound never turns into words for this long.
    var maxWithoutWords: TimeInterval = 15
    /// Stop after this long in total.
    var maxTotal: TimeInterval = 180

    private static let dangling: Set<String> = [
        "and", "or", "but", "so", "because", "then", "also", "plus", "if", "when", "while", "until", "unless",
        "to", "the", "a", "an", "of", "for", "with", "about", "from", "into", "on", "in", "at", "by", "my", "your",
        "his", "her", "their", "our", "this", "that", "these", "those", "which", "who", "what", "where", "how",
        "is", "are", "was", "be", "i", "we", "you", "can", "could", "should", "would", "will", "please", "like",
        "um", "uh", "erm", "hmm", "maybe", "just", "some", "any", "more", "than", "as", "it's", "i'm", "let's",
    ]

    /// True when the text so far sounds like you're mid-sentence.
    static func soundsUnfinished(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = t.last else { return false }
        if ",-–—:;".contains(last) { return true }
        if ".?!".contains(last) { return false }  // the recognizer closed the sentence
        let word = t.split(whereSeparator: { $0.isWhitespace }).last.map {
            $0.lowercased().trimmingCharacters(in: .punctuationCharacters)
        } ?? ""
        return dangling.contains(word)
    }

    /// Seconds of quiet allowed after `text` before ending.
    func pause(after text: String) -> TimeInterval {
        if Self.soundsUnfinished(text) { return basePause + unfinishedExtra }
        let words = text.split(whereSeparator: { $0.isWhitespace }).count
        return words <= 2 ? basePause + shortExtra : basePause
    }
}

/// The listening state over time. Feed it words and sound levels; ask it what to do.
struct EndpointState {
    var policy = EndpointPolicy()
    private(set) var startedAt: Date
    private(set) var lastWordAt: Date?
    private(set) var lastSoundAt: Date
    private(set) var text = ""
    private(set) var nudged = false
    private(set) var floor = NoiseFloor()

    init(policy: EndpointPolicy = EndpointPolicy(), now: Date) {
        self.policy = policy
        startedAt = now
        lastSoundAt = now
    }

    mutating func heard(_ text: String, at now: Date) {
        guard text != self.text, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        self.text = text
        lastWordAt = now
        lastSoundAt = now
        nudged = false
    }

    mutating func level(_ l: Float, at now: Date) {
        if floor.isSpeech(l) { lastSoundAt = now }
        floor.add(l)
    }

    mutating func decide(at now: Date) -> EndpointDecision {
        guard let lastWord = lastWordAt else {
            return now.timeIntervalSince(startedAt) > policy.firstWordWait ? .end(unfinished: false) : .keepListening
        }
        let unfinished = EndpointPolicy.soundsUnfinished(text)
        if now.timeIntervalSince(lastWord) > policy.maxWithoutWords || now.timeIntervalSince(startedAt) > policy.maxTotal {
            return .end(unfinished: unfinished)
        }
        let quiet = now.timeIntervalSince(max(lastWord, lastSoundAt))
        guard quiet > policy.pause(after: text) else { return .keepListening }
        if unfinished && !nudged {
            nudged = true
            lastSoundAt = now  // a fresh window to carry on
            return .nudge
        }
        return .end(unfinished: unfinished)
    }
}

/// Tracks the room's background level so a fan or AC doesn't count as talking.
/// Only quiet sound moves the estimate, so talking for a long time doesn't raise it.
struct NoiseFloor {
    private(set) var value: Float = 0.03
    /// Minimum level that counts as talking, whatever the room.
    var minSpeech: Float = 0.12

    func isSpeech(_ l: Float) -> Bool { l > max(minSpeech, value * 3) }

    mutating func add(_ l: Float) {
        if l < value { value = max(0.002, l) }        // drops fast
        else if l < value * 2 { value += (l - value) * 0.01 }  // rises slowly, ignoring speech
    }
}

/// The speech recognizer ends a task on its own (a long pause, its ~1 minute limit, or an error).
/// Decides whether to start another task and keep listening, or give up.
struct SegmentGuard {
    /// Segments that ended quickly without hearing anything, in a row.
    private(set) var quickFailures = 0
    var maxQuickFailures = 3
    var quickSeconds: TimeInterval = 2

    /// Returns true to start a new recognition task.
    mutating func shouldRestart(heardWords: Bool, lasted seconds: TimeInterval) -> Bool {
        if heardWords || seconds >= quickSeconds {
            quickFailures = 0
            return true
        }
        quickFailures += 1
        return quickFailures < maxQuickFailures
    }
}

/// Joins text from successive recognition tasks.
func joinTranscript(_ committed: String, _ segment: String) -> String {
    let a = committed.trimmingCharacters(in: .whitespaces)
    let b = segment.trimmingCharacters(in: .whitespaces)
    if a.isEmpty { return b }
    if b.isEmpty { return a }
    return a + " " + b
}
