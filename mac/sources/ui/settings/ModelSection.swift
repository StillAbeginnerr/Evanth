// Settings → Model: pick the Claude model, or add another model id.
import AppKit
import SwiftUI

struct ModelSection: View {
    @AppStorage(ModelCatalog.selectedKey) private var selected = ModelCatalog.defaultID
    @State private var models = ModelCatalog.standard.all
    @State private var adding = false
    @State private var newID = ""
    @State private var newName = ""
    @State private var newIn = ""
    @State private var newOut = ""
    @State private var error: String?

    var body: some View {
        Section("Model") {
            Picker("Model", selection: $selected) {
                ForEach(models) { m in Text(m.label).tag(m.id) }
            }
            Text("Prices are $ per million tokens (input / output). The change applies to your next message.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(models.filter(\.custom)) { m in
                HStack {
                    Text(m.name)
                    Text(m.id).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Remove", role: .destructive) {
                        ModelCatalog.standard.remove(m.id)
                        reload()
                    }
                }
            }
            DisclosureGroup("Add a model", isExpanded: $adding) {
                TextField("Model ID", text: $newID, prompt: Text("claude-opus-5"))
                TextField("Name (optional)", text: $newName, prompt: Text("Claude Opus 5"))
                HStack {
                    TextField("Input $/M (optional)", text: $newIn, prompt: Text("5"))
                    TextField("Output $/M (optional)", text: $newOut, prompt: Text("25"))
                }
                if let error { Text(error).font(.caption).foregroundStyle(.red) }
                Text("Any Claude model ID your account can use. \(Brand.name) needs Claude 4.6 or newer for its tools and thinking.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Add and use") { add() }
                    .disabled(newID.trimmed.isEmpty)
            }
        }
        .onAppear(perform: reload)
    }

    private func add() {
        let pin = Double(newIn.trimmed) ?? 0, pout = Double(newOut.trimmed) ?? 0
        if (!newIn.trimmed.isEmpty && Double(newIn.trimmed) == nil) || (!newOut.trimmed.isEmpty && Double(newOut.trimmed) == nil) {
            error = "Prices must be numbers, like 5 or 0.25."
            return
        }
        if let e = ModelCatalog.standard.add(id: newID, name: newName, priceIn: pin, priceOut: pout) {
            error = e
            return
        }
        selected = newID.trimmed
        newID = ""; newName = ""; newIn = ""; newOut = ""; error = nil
        adding = false
        reload()
    }

    private func reload() {
        models = ModelCatalog.standard.all
        selected = ModelCatalog.standard.current.id
    }
}
