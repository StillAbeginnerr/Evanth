// Background tasks and routine runs in the bar: the live strip, the task list and one row per task.
import AppKit
import SwiftUI

struct TasksCard: View {
    @ObservedObject var manager = BackgroundTasks.shared
    @ObservedObject var routines = Routines.shared
    @State private var open: UUID?
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Background tasks").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                if manager.tasks.contains(where: { $0.finished != nil }) {
                    Button("Clear finished") { manager.clearFinished() }.buttonStyle(.plain).font(.system(size: 12))
                }
                Button("Close", action: close).buttonStyle(.plain).font(.system(size: 12))
            }
            .padding(.horizontal, 8)
            if manager.tasks.isEmpty && routines.running.isEmpty {
                Text("Start a message with & to run it in the background, e.g. “& find 10 leads”. Up to 4 run at once.")
                    .font(.system(size: 13)).foregroundStyle(.secondary).padding(8)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(routines.running), id: \.self) { id in
                        if let s = Routines.shared.liveSession(id) {
                            RoutineRunRow(id: id, name: Store.shared.routines.first { $0.id == id }?.name ?? "Routine", session: s,
                                          expanded: open == id) { open = open == id ? nil : id }
                        }
                    }
                    ForEach(manager.tasks) { t in
                        TaskRow(task: t, expanded: open == t.id) { open = open == t.id ? nil : t.id }
                    }
                }
            }
            .frame(maxHeight: 420)
        }
        .padding(12)
        .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct TaskRow: View {
    @ObservedObject var task: BgTask
    @ObservedObject var session: ChatSession
    let expanded: Bool
    let toggle: () -> Void

    init(task: BgTask, expanded: Bool, toggle: @escaping () -> Void) {
        self.task = task
        self.session = task.session
        self.expanded = expanded
        self.toggle = toggle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: toggle) {
                HStack(spacing: 10) {
                    Group {
                        if task.needsYou {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                        } else if task.finished != nil {
                            Image(systemName: task.status == "Done" ? "checkmark.circle.fill" : "xmark.circle").foregroundStyle(task.status == "Done" ? .green : .secondary)
                        } else if task.started {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "clock").foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                        Text(task.status).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).rotationEffect(.degrees(expanded ? 90 : 0)).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded || task.needsYou {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(session.items.filter { $0.role != .user }) { item in
                        BarItemView(item: item, session: session)
                    }
                    HStack(spacing: 8) {
                        if !task.answer.isEmpty {
                            PillButton(title: "Copy answer") { session.copy(task.answer) }
                        }
                        if task.finished == nil {
                            PillButton(title: "Stop") { BackgroundTasks.shared.stop(task) }
                        } else {
                            PillButton(title: "Remove") { BackgroundTasks.shared.remove(task) }
                        }
                    }
                }
                .padding(.leading, 28)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(task.needsYou ? 0.5 : 0.25)))
    }
}

/// A routine that's running right now, with its live steps.
struct RoutineRunRow: View {
    let id: UUID
    let name: String
    @ObservedObject var session: ChatSession
    let expanded: Bool
    let toggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: toggle) {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small).frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Routine · \(name)").font(.system(size: 14, weight: .medium)).lineLimit(1)
                        Text(liveStep(session))
                            .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).rotationEffect(.degrees(expanded ? 90 : 0)).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(session.items.filter { $0.role != .user }) { item in
                        BarItemView(item: item, session: session)
                    }
                    PillButton(title: "Stop") { Routines.shared.stop(id) }
                }
                .padding(.leading, 28)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color.primary.opacity(0.05)))
    }
}

/// A live strip under the bar: every background task and routine, and what each is doing this second.
struct ProcessStrip: View {
    @ObservedObject var tasks = BackgroundTasks.shared
    @ObservedObject var routines = Routines.shared
    let openAll: () -> Void

    var body: some View {
        let running = tasks.tasks.filter { $0.started && $0.finished == nil }
        let routineIDs = Array(routines.running)
        if !running.isEmpty || !routineIDs.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(routineIDs, id: \.self) { id in
                    if let s = Routines.shared.liveSession(id) {
                        StripRow(name: "Routine · " + (Store.shared.routines.first { $0.id == id }?.name ?? "Routine"), session: s)
                    }
                }
                ForEach(running) { t in StripRow(name: t.title, session: t.session) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .glass(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture(perform: openAll)
            .help("Click to see every step")
        }
    }
}

private struct StripRow: View {
    let name: String
    @ObservedObject var session: ChatSession

    var body: some View {
        let waiting = session.items.contains { $0.role == .approval && $0.status == .pending }
        HStack(spacing: 8) {
            if waiting {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange).font(.system(size: 12))
            } else {
                ProgressView().controlSize(.mini)
            }
            Text(name).font(.system(size: 12, weight: .semibold)).lineLimit(1).layoutPriority(1)
            Text(liveStep(session)).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
        }
    }
}
