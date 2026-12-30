// The Today card in the empty bar: today's events and the to-dos due.
import AppKit
import SwiftUI

@MainActor
final class TodayModel: ObservableObject {
    static let shared = TodayModel()
    @Published private(set) var events: [EventItem] = []
    @Published private(set) var todos: [TodoItem] = []
    @Published private(set) var loaded = false

    var hasAccess: Bool { Today.shared.calendarAllowed || Today.shared.remindersAllowed }

    func refresh() async {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let end = cal.date(byAdding: .day, value: 1, to: start)!
        events = Today.shared.calendarAllowed ? Today.shared.events(from: start, to: end) : []
        todos = Today.shared.remindersAllowed ? await Today.shared.openReminders(dueBy: end) : []
        loaded = true
    }

    func complete(_ t: TodoItem) {
        guard (try? Today.shared.completeReminder(id: t.id)) != nil else { return }
        Store.shared.record("☑︎", "Marked done in Reminders: \(t.title)", undo: .reopenReminder(id: t.id))
        withAnimation(.easeOut(duration: 0.25)) { todos.removeAll { $0.id == t.id } }
    }
}

struct TodayCard: View {
    @ObservedObject var model = TodayModel.shared
    let ask: (String) -> Void
    /// false when it sits inside another glass card.
    var framed = true

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    var body: some View {
        let upcoming = model.events.filter { $0.allDay || $0.end > Date() }
        HStack(alignment: .top, spacing: 26) {
            VStack(alignment: .leading, spacing: 10) {
                CardLabel(text: "Today", trailing: upcoming.isEmpty ? nil : "\(upcoming.count) event\(upcoming.count == 1 ? "" : "s")")
                if upcoming.isEmpty {
                    Text("Nothing else on the calendar.").font(.system(size: 13.5)).foregroundStyle(.secondary)
                }
                ForEach(Array(upcoming.prefix(4).enumerated()), id: \.element.id) { i, e in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(e.allDay ? "All day" : Self.time.string(from: e.start))
                            .font(.system(size: 13.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(i == 0 ? Jv.cyan : Color.secondary)
                            .frame(width: 52, alignment: .leading)
                        Text(e.title).font(.system(size: 14)).lineLimit(1)
                        if i == 0, !e.allDay, e.start > Date(), e.start.timeIntervalSinceNow < 3600 {
                            Text("in \(max(1, Int(e.start.timeIntervalSinceNow / 60))) min")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 10) {
                CardLabel(text: "Due", trailing: "Reminders")
                if model.todos.isEmpty {
                    Text("Nothing due. Say “remind me to…”").font(.system(size: 13.5)).foregroundStyle(.secondary)
                }
                ForEach(Array(model.todos.prefix(4)), id: \.id) { t in
                    HStack(spacing: 10) {
                        Button { model.complete(t) } label: {
                            Circle()
                                .strokeBorder(overdue(t) ? Jv.dawn : Jv.cyan, lineWidth: 1.5)
                                .frame(width: 16, height: 16)
                                .contentShape(Circle().inset(by: -8))
                        }
                        .buttonStyle(.plain)
                        .help("Mark done")
                        .accessibilityLabel("Mark \(t.title) done")
                        Text(t.title).font(.system(size: 14)).lineLimit(1)
                        Spacer(minLength: 4)
                        if let d = t.due {
                            Text(overdue(t) ? "late" : (t.hasTime ? Self.time.string(from: d) : ""))
                                .font(.system(size: 12))
                                .foregroundStyle(overdue(t) ? Jv.dawn : Color.secondary)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
        .modifier(OptionalGlass(on: framed))
    }

    private func overdue(_ t: TodoItem) -> Bool {
        guard let d = t.due else { return false }
        return t.hasTime ? d < Date() : d < Calendar.current.startOfDay(for: Date())
    }
}
