// "Hey Jarvis": listens for the wake word on this Mac, then hands the question to the bar.
import AVFoundation
import AppKit
import Speech
import Combine

/// Listens on-device for the word "Jarvis", then takes what you say next as a question and answers out loud.
/// Audio never leaves the Mac: it only runs where on-device recognition is supported.
@MainActor
final class WakeWord: ObservableObject {
    static let shared = WakeWord()
    @Published private(set) var capturing = false
    @Published private(set) var level: Float = 0
    @Published private(set) var status = "Off"

    static var on: Bool { UserDefaults.standard.object(forKey: "wakeWordOn") as? Bool ?? true }

    private let engine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var running = false
    private var paused = 0
    private var command = ""
    private var recycle: Timer?
    private let endpoint = Endpointer()

    func start() {
        guard Self.on else { status = "Off"; return }
        Task {
            guard Dictation.micAllowed, Dictation.speechAllowed else {
                status = "Needs Microphone and Speech Recognition permission"
                return
            }
            guard let r = recognizer, r.supportsOnDeviceRecognition else {
                status = "On-device speech isn't available on this Mac, so the wake word stays off"
                return
            }
            listen()
        }
    }

    func stopAll() {
        teardown()
        status = "Off"
    }

    func pause() {
        paused += 1
        teardown()
    }

    func resume() {
        paused = max(0, paused - 1)
        if paused == 0 && Self.on && !running {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                if self.paused == 0 && !self.running { self.start() }
            }
        }
    }

    private func listen() {
        guard paused == 0, !running, let recognizer else { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.requiresOnDeviceRecognition = true
        req.contextualStrings = [Brand.name, "Hey \(Brand.name)"]
        request = req
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { [weak self] buf, _ in
            req.append(buf)
            let l = Dictation.rms(buf)
            Task { @MainActor in
                guard let self else { return }
                self.level = l
                if self.capturing { self.endpoint.level(l) }
            }
        }
        engine.prepare()
        do { try engine.start() } catch {
            input.removeTap(onBus: 0)
            status = "Couldn't use the microphone"
            return
        }
        running = true
        status = "Listening for “\(Brand.name)”"
        command = ""
        capturing = false
        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let failed = error != nil
            Task { @MainActor in
                guard let self, self.running else { return }
                if let text { self.heard(text) }
                if failed {
                    // Don't throw away a half-heard command when the recognizer gives out.
                    if self.capturing && !self.command.isEmpty { self.finishCommand() } else { self.restart() }
                }
            }
        }
        // Recognition tasks are limited to about a minute: start a fresh one regularly while waiting.
        recycle?.invalidate()
        recycle = Timer.scheduledTimer(withTimeInterval: 50, repeats: false) { _ in
            MainActor.assumeIsolated { if !WakeWord.shared.capturing { WakeWord.shared.restart() } }
        }
    }

    private func heard(_ text: String) {
        let lower = text.lowercased()
        guard let r = lower.range(of: Brand.wakeWord.lowercased(), options: .backwards) else { return }
        let after = String(text[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        if !capturing {
            capturing = true
            NSSound(named: "Tink")?.play()
            endpoint.onNudge = { NSSound(named: "Pop")?.play() }  // trailed off mid-sentence: "go on?"
            endpoint.onEnd = { _ in WakeWord.shared.finishCommand() }
            endpoint.begin()  // waits for you to start, then for you to finish
        }
        if after != command {
            command = after
            if !after.isEmpty { endpoint.heard(after) }
        }
    }

    private func finishCommand() {
        let q = command
        teardown()
        if q.isEmpty {
            Announcer.shared.say("Yes\(JarvisVoice.userName.isEmpty ? "" : ", " + JarvisVoice.userName)? Press Option Space when you need me.")
            return
        }
        let app = AppDelegate.shared!
        let session = app.session
        if session.busy {
            Announcer.shared.say("One moment, I'm still on the last thing.")
            return
        }
        app.showPassive()
        paused += 1
        session.onFinish = { [weak session] in
            session?.onFinish = nil
            let answer = session?.items.last { $0.role == .assistant }?.text ?? ""
            WakeWord.shared.paused = max(0, WakeWord.shared.paused - 1)
            if answer.isEmpty {
                WakeWord.shared.resume()
            } else {
                Announcer.shared.say(String(answer.prefix(700)))
            }
        }
        session.send(q)
    }

    private func restart() {
        teardown()
        if paused == 0 && Self.on {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                self.listen()
            }
        }
    }

    private func teardown() {
        endpoint.end()
        recycle?.invalidate()
        if running {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        running = false
        capturing = false
        level = 0
        if paused > 0 { status = "Paused" }
    }
}
