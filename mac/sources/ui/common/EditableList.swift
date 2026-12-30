// An editable list row and the add bar under it, shared by Memory, Rules and Commands.
import AppKit
import SwiftUI

struct EditableRow: View {
    let id: String
    let onSave: (String) -> Void
    let onDelete: () -> Void
    @State private var draft: String

    init(id: String, text: String, onSave: @escaping (String) -> Void, onDelete: @escaping () -> Void) {
        self.id = id
        self.onSave = onSave
        self.onDelete = onDelete
        _draft = State(initialValue: text)
    }

    var body: some View {
        HStack {
            Text(id).font(.caption.monospaced()).foregroundStyle(.secondary).frame(width: 30, alignment: .leading)
            TextField("", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .onSubmit { onSave(draft.trimmed) }
            Button(action: onDelete) { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .help("Delete")
        }
    }
}

struct AddBar: View {
    let placeholder: String
    let onAdd: (String) -> Void
    @State private var text = ""

    var body: some View {
        HStack {
            TextField(placeholder, text: $text).textFieldStyle(.roundedBorder).onSubmit(add)
            Button("Add", action: add).disabled(text.trimmed.isEmpty)
        }
        .padding(12)
    }

    private func add() {
        let t = text.trimmed
        guard !t.isEmpty else { return }
        onAdd(t)
        text = ""
    }
}
