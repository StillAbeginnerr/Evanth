// Dictation for the glass bar: speech → text with Apple's Speech framework (on-device when supported).
import AppKit
import AVFoundation
import Speech

// MARK: - Knowing when you've finished talking

/// Runs EndpointState (Endpoint.swift) on a timer.
@MainActor
final class Endpointer {
    /// Seconds of quiet after a finished-sounding sentence. Change with `defaults write local.jarvis pauseSeconds 3`.
    static var policy: EndpointPolicy {
        var p = EndpointPolicy()
        let v = UserDefaults.standard.double(forKey: "pauseSeconds")
        if v > 0 { p.basePause = v }
        return p
    }

    var onNudge: (() -> Void)?
    var onEnd: ((_ unfinished: Bool) -> Void)?

    private var ticker: Timer?
    private var state = EndpointState(now: Date())

    func begin() {
        state = EndpointState(policy: Self.policy, now: Date())
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    func end() {
        ticker?.invalidate()
        ticker = nil
    }

    func heard(_ text: String) { state.heard(text, at: Date()) }
    func level(_ l: Float) { state.level(l, at: Date()) }

    private func tick() {
        switch state.decide(at: Date()) {
        case .keepListening: break
        case .nudge:
            VoiceLog.write("nudge after: \(state.text)")
            onNudge?()
        case .end(let unfinished):
            VoiceLog.write("end (unfinished: \(unfinished)) text: \(state.text)")
            end()
            onEnd?(unfinished)
        }
    }
}

/// A short log of what the mic did, in ~/Library/Logs/Jarvis/voice.log, to debug listening problems.
enum VoiceLog {
    private static let url: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Jarvis")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("voice.log")
    }()

    static func write(_ line: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let data = Data("\(stamp) \(line)\n".utf8)
        if let h = try? FileHandle(forWritingTo: url) {
            defer { try? h.close() }
            if (try? h.seekToEnd()) ?? 0 > 2_000_000 { try? h.truncate(atOffset: 0) }
            try? h.write(contentsOf: data)
        } else {
            try? data.write(to: url)
        }
    }
}

/// Hands the current recognition request to the audio thread, so a request can be swapped without
/// reinstalling the microphone tap.
final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var req: SFSpeechAudioBufferRecognitionRequest?
    func set(_ r: SFSpeechAudioBufferRecognitionRequest?) { lock.lock(); req = r; lock.unlock() }
    func append(_ b: AVAudioPCMBuffer) { lock.lock(); let r = req; lock.unlock(); r?.append(b) }
}

@MainActor
final class Dictation: ObservableObject {
    static let shared = Dictation()

    @Published var listening = false
    @Published var level: Float = 0
    /// True after a pause that sounded unfinished, while it waits for you to go on.
    @Published var waitingForMore = false

    /// Live transcript while you speak.
    var onText: ((String) -> Void)?
    /// Called when listening ends: the final text, and whether to send it now (you finished talking).
    /// If you trailed off mid-sentence it's false, so the text stays in the box for you to finish.
    var onFinish: ((String, Bool) -> Void)?

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer()
    private let box = RequestBox()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let endpoint = Endpointer()
    /// Text from earlier recognition segments (the recognizer finalises on long pauses and after about a minute).
    private var committed = ""
    private var segment = ""
    private var generation = 0
    private var segmentStarted = Date()
    private var segments = SegmentGuard()

    private var latest: String { joinTranscript(committed, segment) }

    static var micAllowed: Bool { AVCaptureDevice.authorizationStatus(for: .audio) == .authorized }
    static var speechAllowed: Bool { SFSpeechRecognizer.authorizationStatus() == .authorized }

    static func requestPermissions() async -> Bool {
        let mic = await AVCaptureDevice.requestAccess(for: .audio)
        let speech: Bool = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        return mic && speech
    }

    /// Starts listening. Returns an error message if it can't.
    func start() async -> String? {
        guard !listening else { return nil }
        guard await Self.requestPermissions() else {
            return "Allow Microphone and Speech Recognition for \(Brand.name) in Settings to use the mic."
        }
        guard let recognizer, recognizer.isAvailable else { return "Speech recognition isn't available right now." }

        committed = ""
        segment = ""
        segments = SegmentGuard()
        waitingForMore = false
        VoiceLog.write("dictation start (on-device: \(recognizer.supportsOnDeviceRecognition))")
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let box = self.box
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { [weak self] buf, _ in
            box.append(buf)
            let level = Dictation.rms(buf)
            Task { @MainActor in
                guard let self, self.listening else { return }
                self.level = level
                self.endpoint.level(level)
            }
        }
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            return "Couldn't start the microphone."
        }
        listening = true

        endpoint.onNudge = { [weak self] in
            self?.waitingForMore = true
            NSSound(named: "Pop")?.play()  // "go on?"
        }
        endpoint.onEnd = { [weak self] unfinished in self?.finish(send: !unfinished) }
        endpoint.begin()
        beginSegment(recognizer)
        return nil
    }

    /// One recognition task. When it finalises on its own (a long pause, or its ~1 minute limit),
    /// keep what it heard and start another, instead of ending while you're still talking.
    private func beginSegment(_ recognizer: SFSpeechRecognizer) {
        // Close the previous task cleanly before starting another: two at once confuse the recognizer.
        generation += 1
        request?.endAudio()
        task?.cancel()
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        request = req
        box.set(req)
        segment = ""
        segmentStarted = Date()
        let gen = generation
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let done = error != nil || (result?.isFinal ?? false)
            let why = error.map { "error \(($0 as NSError).domain) \(($0 as NSError).code): \($0.localizedDescription)" } ?? "final"
            Task { @MainActor in
                guard let self, self.listening, gen == self.generation else { return }
                if let text, !text.isEmpty {
                    self.segment = text
                    self.waitingForMore = false
                    self.onText?(self.latest)
                    self.endpoint.heard(self.latest)
                }
                if done {
                    let heard = !self.segment.isEmpty
                    let lasted = Date().timeIntervalSince(self.segmentStarted)
                    VoiceLog.write("segment ended (\(why)) after \(String(format: "%.1f", lasted))s, heard: \(heard)")
                    if heard { self.committed = self.latest; self.segment = "" }
                    if self.segments.shouldRestart(heardWords: heard, lasted: lasted) {
                        self.beginSegment(recognizer)
                    } else {
                        VoiceLog.write("recognizer keeps failing, stopping")
                        self.finish(send: false)
                    }
                }
            }
        }
    }

    /// Stops listening. `bySilence: true` sends the text; false leaves it for you to edit.
    func stop(bySilence: Bool) {
        finish(send: bySilence)
    }

    private func finish(send: Bool) {
        guard listening else { return }
        VoiceLog.write("dictation finish (send: \(send)) text: \(latest)")
        listening = false
        waitingForMore = false
        endpoint.end()
        generation += 1
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        box.set(nil)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        level = 0
        onFinish?(latest, send)
    }

    nonisolated static func rms(_ buf: AVAudioPCMBuffer) -> Float {
        guard let ch = buf.floatChannelData?[0] else { return 0 }
        let n = Int(buf.frameLength)
        guard n > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<n { sum += ch[i] * ch[i] }
        return min(1, (sum / Float(n)).squareRoot() * 10)
    }
}

// MARK: - Read answers aloud

@MainActor
final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    static let shared = Speaker()
    @Published var speakingID: UUID?
    private let synth = AVSpeechSynthesizer()

    override init() {
        super.init()
        synth.delegate = self
    }

    /// Speaks an answer (Markdown removed). Calling it again for the same answer stops it.
    func toggle(_ text: String, id: UUID) {
        if speakingID == id {
            stop()
            return
        }
        synth.stopSpeaking(at: .immediate)
        if speakingID == nil { WakeWord.shared.pause() }  // don't hear its own voice
        synth.speak(JarvisVoice.utterance(text))
        speakingID = id
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        if speakingID != nil { WakeWord.shared.resume() }
        speakingID = nil
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in
            if self.speakingID != nil { WakeWord.shared.resume() }
            self.speakingID = nil
        }
    }
}
