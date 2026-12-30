// Memory: the facts Jarvis keeps about you, editable and deletable.
import AppKit
import SwiftUI

struct MemoryView: View {
    @ObservedObject var store = Store.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("What \(Brand.name) knows about you. It's used in every answer. Click a line to edit it, then press Return to save.")
                .font(.caption).foregroundStyle(.secondary).padding(14)
            List {
                if store.memories.isEmpty {
                    Text("Nothing yet. Say “remember that …” in chat, or add it below.").foregroundStyle(.secondary)
                }
                ForEach(store.memories) { m in
                    EditableRow(id: m.id, text: m.text,
                                onSave: { store.updateMemory(m.id, text: $0) },
                                onDelete: { _ = store.deleteMemory(m.id) })
                        .id(m.id + m.text)
                }
            }
            AddBar(placeholder: "Add something to remember…") { _ = store.addMemory($0) }
        }
    }
}
