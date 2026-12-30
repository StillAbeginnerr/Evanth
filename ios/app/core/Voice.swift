// Talking to Jarvis on the phone: dictation into the message box, and reading replies aloud.
import AVFoundation
import Speech

@Observable
@MainActor
final class Voice {
    private(set) var listening = false
    private(set) var transcript = ""
    /// Called once with the final transcript when dictation ends by a mic tap or a final result.
    var onFinish: ((String) -> Void)?
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var session = 0
    private let synth = AVSpeechSynthesizer()

    /// Words Jarvis users say often, so the recognizer favours them over sound-alikes.
    private static let jarvisTerms = [
        "\(Brand.name)", "Hey \(Brand.name)", "Mac", "MacBook", "Face ID", "Tailscale", "iMessage", "WhatsApp", "Slack",
        "Gmail", "Safari", "Chrome", "Finder", "Notes", "Calendar", "Reminders", "Spotlight", "screenshot",
        "routine", "routines", "briefing", "leads", "approve", "allow", "deny"
    ]

    /// The tap on the mic: stop if listening (and send what was heard), otherwise start.
    func toggle() { listening ? finish() : start() }

    func start() { Voice.requestAccess(self) }

    // Closures made here are not main-actor isolated, so the framework's background callbacks don't trip the main-queue check.
    nonisolated static func requestAccess(_ voice: Voice) {
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else { return }
            AVAudioApplication.requestRecordPermission { granted in
                guard granted else { return }
                Task { @MainActor in voice.begin() }
            }
        }
    }

    nonisolated static func resultHandler(_ voice: Voice, session: Int) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let text = result?.bestTranscription.formattedString
            let finished = error != nil || result?.isFinal == true
            Task { @MainActor in
                guard voice.session == session else { return }
                if let text { voice.transcript = text }
                if finished { voice.complete() }
            }
        }
    }

    /// The user's own locale if the recognizer supports it, then Indian English, then the system default.
    private static func makeRecognizer() -> SFSpeechRecognizer? {
        let supported = Set(SFSpeechRecognizer.supportedLocales().map { $0.identifier(.bcp47) })
        for id in [Locale.current.identifier(.bcp47), "en-IN"] where supported.contains(id) {
            if let r = SFSpeechRecognizer(locale: Locale(identifier: id)) { return r }
        }
        return SFSpeechRecognizer()
    }

    private func begin() {
        teardown()
        guard let recognizer = Voice.makeRecognizer(), recognizer.isAvailable else { return }
        synth.stopSpeaking(at: .immediate)
        let audio = AVAudioSession.sharedInstance()
        do {
            try audio.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
            try audio.setActive(true, options: .notifyOthersOnDeactivation)
        } catch { return }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        req.contextualStrings = Voice.jarvisTerms
        // Server recognition is more accurate for accented English than on-device, so don't force on-device.
        req.requiresOnDeviceRecognition = false
        request = req
        transcript = ""

        let node = engine.inputNode
        let format = node.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else { teardown(); return }
        node.installTap(onBus: 0, bufferSize: 1024, format: format, block: Voice.tapBlock(req))
        engine.prepare()
        do { try engine.start() } catch { teardown(); return }
        listening = true
        task = recognizer.recognitionTask(with: req, resultHandler: Voice.resultHandler(self, session: session))
    }

    // Built outside the main actor: the audio thread calls this block directly.
    nonisolated static func tapBlock(_ req: SFSpeechAudioBufferRecognitionRequest) -> AVAudioNodeTapBlock {
        { buffer, _ in req.append(buffer) }
    }

    /// Mic tapped to stop: stop the mic, give the recognizer a moment to settle on its final words, then deliver.
    func finish() {
        guard listening else { return }
        stopAudio()
        request?.endAudio()
        listening = false
        let current = session
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1500))
            if self.session == current { self.complete() }
        }
    }

    /// Stop without sending (for example, the Send button was tapped mid-dictation).
    func stop() {
        guard listening || task != nil || engine.isRunning else { return }
        teardown()
    }

    /// Recognition is done: tear down once and hand the transcript over.
    private func complete() {
        guard task != nil else { return }
        let text = transcript
        teardown()
        onFinish?(text)
    }

    private func stopAudio() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
    }

    /// Release the mic, the tap and the recognition task; stale callbacks from this session are ignored.
    private func teardown() {
        stopAudio()
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        session += 1
        listening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func speak(_ text: String) {
        synth.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: Locale.current.identifier)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        synth.speak(utterance)
    }
}


// MARK: - Photos: shrink on a background thread before upload
