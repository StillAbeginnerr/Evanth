// Jarvis speaking first: the natural voice it uses, the morning brief, and gentle nudges at the right moment.
import AVFoundation
import AppKit
import IOKit.ps

enum JarvisVoice {
    /// The best installed English voice: a British premium or enhanced voice if there is one.
    static let best: AVSpeechSynthesisVoice? = {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("en") }
        func rank(_ v: AVSpeechSynthesisVoice) -> Int {
            var r = 0
            switch v.quality {
            case .premium: r += 100
            case .enhanced: r += 50
            default: break
            }
            if v.language == "en-GB" { r += 20 }
            if v.name.contains("Daniel") || v.name.contains("Jamie") || v.name.contains("Oliver") { r += 10 }
            if v.voiceTraits.contains(.isNoveltyVoice) { r -= 1000 }
            return r
        }
        return voices.max { rank($0) < rank($1) }
    }()

    static var name: String { best.map { "\($0.name) (\($0.language))" } ?? "System default" }
    static var isHighQuality: Bool { (best?.quality ?? .default) != .default }

    static func utterance(_ text: String) -> AVSpeechUtterance {
        var plain = text
        for mark in ["**", "__", "`", "#", "> ", "- "] { plain = plain.replacingOccurrences(of: mark, with: "") }
        let u = AVSpeechUtterance(string: plain)
        u.voice = best
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.96
        u.pitchMultiplier = 0.95
        return u
    }

    /// The user's first name, for a personal touch.
    static var userName: String {
        NSFullUserName().split(separator: " ").first.map(String.init) ?? ""
    }
}

// MARK: - Speaking first

@MainActor
final class Announcer {
    static let shared = Announcer()
    private let synth = AVSpeechSynthesizer()
    private var timer: Timer?
    private var warnedBattery: Int?
    var speaking: Bool { synth.isSpeaking }

    static var on: Bool { UserDefaults.standard.object(forKey: "speakFirst") as? Bool ?? true }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated { Announcer.shared.tick() }
        }
        // Brief as soon as the Mac wakes (or is unlocked) in the morning, not on the next minute tick.
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(4))   // let the unlock settle
                    Announcer.shared.tick()
                }
            }
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(3))
                Announcer.shared.tick()
            }
        }
    }

    /// Says something out loud, unless it's quiet hours, the screen is locked, or you're dictating.
    func say(_ text: String, notifyTitle: String? = nil) {
        if let notifyTitle { Mac.notify(notifyTitle, text) }
        guard Self.on, !Mac.screenLocked, !Dictation.shared.listening else { return }
        let hour = Calendar.current.component(.hour, from: Date())
        guard hour >= 7 && hour < 23 else { return }
        WakeWord.shared.pause()
        synth.stopSpeaking(at: .immediate)
        synth.speak(JarvisVoice.utterance(text))
        Task { @MainActor in
            while self.synth.isSpeaking { try? await Task.sleep(for: .milliseconds(300)) }
            WakeWord.shared.resume()
        }
    }

    func routineFinished(_ name: String, needsYou: Bool) {
        let who = JarvisVoice.userName
        if needsYou {
            say("\(who.isEmpty ? "" : who + ", ")\(name) needs you for a moment.")
        } else {
            say("\(name) is ready\(who.isEmpty ? "" : ", " + who).")
        }
    }

    private func tick() {
        checkBattery()
        let d = UserDefaults.standard
        let now = Date()
        let cal = Calendar.current
        let hour = cal.component(.hour, from: now)
        let today = cal.startOfDay(for: now).timeIntervalSince1970
        let active = Mac.idleSeconds < 60 && !Mac.screenLocked

        // Good morning, once, the first time you're at the Mac before noon.
        if active, hour >= 5, hour < 12, d.double(forKey: "greetedDay") != today {
            d.set(today, forKey: "greetedDay")
            Task { @MainActor in
                let brief = await self.morningBrief()
                self.say(brief, notifyTitle: "Good morning")
            }
        }
    }

    /// "Brief me now" in Settings: ignores the once-a-day rule, still respects quiet hours.
    func briefNow() async {
        let brief = await morningBrief()
        say(brief, notifyTitle: "Your brief")
    }

    private func morningBrief() async -> String {
        let cal = Calendar.current
        let todays = Store.shared.routines
            .compactMap { r -> (String, Date)? in
                guard r.enabled, let t = r.nextRun, cal.isDateInToday(t), t > Date() else { return nil }
                return (r.name, t)
            }
            .sorted { $0.1 < $1.1 }
            .prefix(3)
        return await Today.shared.morningBrief(routines: Array(todays))
    }

    private func checkBattery() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for src in list {
            guard let d = IOPSGetPowerSourceDescription(info, src)?.takeUnretainedValue() as? [String: Any],
                  let cap = d[kIOPSCurrentCapacityKey] as? Int,
                  let state = d[kIOPSPowerSourceStateKey] as? String else { continue }
            if state == kIOPSACPowerValue { warnedBattery = nil; return }
            for level in [20, 10] where cap <= level && (warnedBattery ?? 100) > level {
                warnedBattery = level
                say("Battery at \(cap) percent. You may want to plug in.")
                return
            }
        }
    }
}
