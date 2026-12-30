// Settings → Today: access to Reminders, Calendar and Mail.
import AppKit
import SwiftUI

/// To-dos (Apple Reminders), calendar (Apple Calendar) and the mail in the morning brief.
struct TodaySection: View {
    @AppStorage("briefMail") private var briefMail = true
    @State private var reminders = Today.shared.remindersAllowed
    @State private var calendar = Today.shared.calendarAllowed
    @State private var briefing = false
    @AppStorage(BriefingScheduler.onKey) private var briefingOn = true
    @AppStorage(BriefingScheduler.timeKey) private var briefingMinutes = 8 * 60

    var body: some View {
        Section("Today: to-dos and calendar") {
            Text("“Remind me to call the dentist at 10” goes to Apple Reminders and events go to Apple Calendar, so they're on your iPhone too. Everything \(Brand.name) adds can be undone in History.")
                .font(.caption).foregroundStyle(.secondary)
            access("Reminders", allowed: reminders, pane: "Privacy_Reminders") {
                reminders = await Today.shared.requestReminders()
            }
            access("Calendar", allowed: calendar, pane: "Privacy_Calendars") {
                calendar = await Today.shared.requestCalendar()
            }
            Toggle(isOn: $briefMail) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Include mail in the morning brief")
                    Text("Reads unread messages from the last day in Apple Mail, only when Mail is open, and mentions just the ones from real people that need you. Nothing is marked read.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Toggle(isOn: $briefingOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Morning Briefing notification")
                    Text("Every day at this time: yesterday, today's plan and what you got done. Read-only. Type “briefing” in the panel to see it any time.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if briefingOn {
                DatePicker("Briefing time", selection: Binding(
                    get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(briefingMinutes) * 60) },
                    set: { d in
                        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                        briefingMinutes = (c.hour ?? 8) * 60 + (c.minute ?? 0)
                    }), displayedComponents: .hourAndMinute)
            }
            Button(briefing ? "Preparing brief…" : "Brief me now") {
                briefing = true
                Task { @MainActor in
                    await Announcer.shared.briefNow()
                    briefing = false
                }
            }
            .disabled(briefing)
        }
    }

    private func access(_ name: String, allowed: Bool, pane: String, ask: @escaping () async -> Void) -> some View {
        HStack {
            Text(name)
            Spacer()
            if allowed {
                Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green).labelStyle(.titleAndIcon)
            } else {
                Button("Allow…") {
                    Task { @MainActor in
                        await ask()
                        if !(name == "Reminders" ? Today.shared.remindersAllowed : Today.shared.calendarAllowed) {
                            Mac.openPrivacy(pane)
                        }
                    }
                }
            }
        }
    }
}
