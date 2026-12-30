// Settings → Routines: the list of routines, their last results, and Run now.
import AppKit
import SwiftUI

struct RoutinesView: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var routines = Routines.shared
    @State private var editing: Routine?

    var body: some View {
        Form {
            Section {
                Text("Tasks \(Brand.name) repeats for you: gathering information, watching an inbox, or replying for you as a secretary. Routines that use apps run only when you've been away from the keyboard for 90 seconds, because they move the mouse and type. ⌥Esc stops any routine. Each run costs a little; see Usage.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Your routines") {
                if store.routines.isEmpty {
                    Text("None yet. Start from a template below.").foregroundStyle(.secondary)
                }
                ForEach(store.routines) { r in row(r) }
                HStack {
                    Button("New routine") { editing = Routine(name: "", instruction: "") }
                    Menu("From a template") {
                        ForEach(Routine.templates, id: \.name) { t in
                            Button(t.name) {
                                var copy = t
                                copy.id = UUID()
                                editing = copy
                            }
                        }
                    }
                    .fixedSize()
                }
            }
            Section("Recent results") {
                if store.routineRuns.isEmpty { Text("Nothing has run yet.").foregroundStyle(.secondary) }
                ForEach(store.routineRuns.reversed().prefix(40)) { run in
                    DisclosureGroup {
                        Text(md(run.result)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(Array(run.log.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.caption).foregroundStyle(.secondary)
                        }
                    } label: {
                        HStack {
                            if run.needsAttention {
                                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                                    .accessibilityLabel("Needs you")
                            }
                            Text(run.name).fontWeight(.medium)
                            Text(run.finished.formatted(.relative(presentation: .named))).foregroundStyle(.secondary)
                            Spacer()
                            Text(money(run.cost)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editing) { r in
            RoutineEditor(routine: r, onSave: { saved in
                if let i = store.routines.firstIndex(where: { $0.id == saved.id }) {
                    store.routines[i] = saved
                } else {
                    store.routines.append(saved)
                }
                editing = nil
            }, onCancel: { editing = nil })
        }
    }

    private func row(_ r: Routine) -> some View {
        let isRunning = routines.running.contains(r.id)
        return HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: Binding(get: { r.enabled }, set: { v in
                if let i = store.routines.firstIndex(where: { $0.id == r.id }) {
                    store.routines[i].enabled = v
                    if v { store.routines[i].nextRun = store.routines[i].next(after: Date()) }
                }
            }))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(r.name).fontWeight(.medium)
                    if r.usesApps { tag("Uses apps") }
                    if r.secretary { tag("Secretary") }
                }
                Text(r.instruction).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Text(isRunning ? "Running now…" : "\(r.scheduleText)" + (r.enabled ? (r.nextRun.map { " · next \($0.formatted(.relative(presentation: .named)))" } ?? "") : " · paused"))
                    .font(.caption)
                    .foregroundStyle(isRunning ? Color.green : Color.secondary)
            }
            Spacer()
            Button("Run now") { routines.run(r) }.disabled(isRunning)
            Button("Edit") { editing = r }
            Button { store.routines.removeAll { $0.id == r.id } } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .accessibilityLabel("Delete \(r.name)")
        }
    }

    private func tag(_ s: String) -> some View {
        Text(s).font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(Color.accentColor.opacity(0.15)))
    }
}
