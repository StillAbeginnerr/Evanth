// Rules: standing instructions Jarvis follows in every answer, each can be turned off.
import AppKit
import SwiftUI

struct RulesView: View {
    @ObservedObject var store = Store.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Standing instructions \(Brand.name) always follows. Switch one off to pause it.")
                .font(.caption).foregroundStyle(.secondary).padding(14)
            List {
                if store.rules.isEmpty {
                    Text("No rules yet. Try “from now on, keep answers short” in chat, or add one below.").foregroundStyle(.secondary)
                }
                ForEach(store.rules) { r in
                    HStack {
                        Toggle("", isOn: Binding(get: { r.enabled }, set: { store.setRule(r.id, enabled: $0) }))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                        EditableRow(id: r.id, text: r.text,
                                    onSave: { store.updateRule(r.id, text: $0) },
                                    onDelete: { _ = store.deleteRule(r.id) })
                            .id(r.id + r.text)
                            .opacity(r.enabled ? 1 : 0.5)
                    }
                }
            }
            AddBar(placeholder: "Add a rule, e.g. “Keep X posts under 280 characters”") { _ = store.addRule($0) }
        }
    }
}
