// Adding or editing a routine: what to do, how often, and whether it may use apps.
import AppKit
import SwiftUI

struct RoutineEditor: View {
    @State private var r: Routine
    @State private var time: Date
    let onSave: (Routine) -> Void
    let onCancel: () -> Void

    init(routine: Routine, onSave: @escaping (Routine) -> Void, onCancel: @escaping () -> Void) {
        _r = State(initialValue: routine)
        _time = State(initialValue: Calendar.current.date(bySettingHour: routine.hour, minute: routine.minute, second: 0, of: Date()) ?? Date())
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        Form {
            Section("Routine") {
                TextField("Name", text: $r.name)
                TextField("What should \(Brand.name) do each time?", text: $r.instruction, axis: .vertical)
                    .lineLimit(4...10)
            }
            Section("When") {
                Picker("Repeat", selection: $r.repeatKind) {
                    ForEach(Routine.Repeat.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                if r.repeatKind == .minutes {
                    Picker("Every", selection: $r.everyMinutes) {
                        ForEach([5, 10, 15, 30, 60, 120, 240], id: \.self) { m in
                            Text(m < 60 ? "\(m) minutes" : "\(m / 60) hour\(m == 60 ? "" : "s")").tag(m)
                        }
                    }
                } else {
                    DatePicker("At", selection: $time, displayedComponents: .hourAndMinute)
                }
            }
            Section("Permissions") {
                Toggle(isOn: $r.usesApps) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Can use apps on screen")
                        Text("Clicks and types in apps like Chrome, Mail or WhatsApp. Runs only when you've been away from the keyboard for 90 seconds.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $r.secretary) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Secretary mode")
                        Text("May send messages and replies for you without asking. Never pays, buys or deletes. Without it, any send is skipped and you're notified instead.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .disabled(!r.usesApps)
            }
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Save") {
                    var saved = r
                    let c = Calendar.current.dateComponents([.hour, .minute], from: time)
                    saved.hour = c.hour ?? 9
                    saved.minute = c.minute ?? 0
                    if !saved.usesApps { saved.secretary = false }
                    saved.nextRun = saved.next(after: Date())
                    onSave(saved)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(r.name.trimmed.isEmpty || r.instruction.trimmed.isEmpty)
            }
        }
        .formStyle(.grouped)
        .frame(width: 540)
    }
}
