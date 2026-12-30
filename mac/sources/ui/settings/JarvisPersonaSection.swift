// Settings → Jarvis mode: the wake word, the voice, speaking first and the briefing.
import AppKit
import SwiftUI

struct JarvisPersonaSection: View {
    @AppStorage("wakeWordOn") private var wake = true
    @AppStorage("speakFirst") private var speakFirst = true
    @AppStorage("hudOn") private var hud = true
    @ObservedObject private var wakeWord = WakeWord.shared

    var body: some View {
        Section("\(Brand.name) mode") {
            Toggle(isOn: $wake) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("“Hey \(Brand.name)” wake word")
                    Text("Say “\(Brand.name)” and your question; the answer is spoken. Speech is recognised on this Mac only. \(wakeWord.status).")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .onChange(of: wake) { _, on in if on { WakeWord.shared.start() } else { WakeWord.shared.stopAll() } }
            Toggle(isOn: $speakFirst) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Speak first")
                    Text("A morning brief when the Mac wakes: today's calendar, to-dos due, the mail that matters and your routines. Also “your routine is ready”, low battery. Quiet from 11 pm to 7 am.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle(isOn: $hud) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Glowing ring")
                    Text("A small ring at the top right while \(Brand.name) listens, works or speaks.").font(.caption).foregroundStyle(.secondary)
                }
            }
            LabeledContent("Voice", value: JarvisVoice.name)
            if !JarvisVoice.isHighQuality {
                Text("For a more natural voice: System Settings → Accessibility → Spoken Content → System voice → Manage Voices, then download an English (UK) Premium or Enhanced voice, such as Daniel or Jamie. Restart \(Brand.name) afterwards.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button("Test voice") { Announcer.shared.say("At your service\(JarvisVoice.userName.isEmpty ? "" : ", " + JarvisVoice.userName).") }
        }
        TodaySection()
        PasswordSection()
    }
}
