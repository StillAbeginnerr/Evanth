// Your own / commands: a name and the prompt it sends.
import AppKit
import SwiftUI

struct CommandsView: View {
    @ObservedObject var store = Store.shared
    @State private var name = ""
    @State private var prompt = ""

    var body: some View {
        Form {
            Section {
                Text("Save prompts you use often. Type /name in the bar to run one; selected text is included automatically. Add words after the command to steer it, e.g. /standup short.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Your commands") {
                if store.customCommands.isEmpty {
                    Text("None yet. Example: name “standup”, prompt “Turn my notes into a 3-line standup: done, doing, blocked.”")
                        .foregroundStyle(.secondary)
                }
                ForEach($store.customCommands) { $c in
                    HStack(alignment: .top) {
                        TextField("name", text: $c.name).frame(width: 120)
                        TextField("prompt", text: $c.prompt, axis: .vertical)
                        Button { store.customCommands.removeAll { $0.id == c.id } } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Delete /\(c.name)")
                    }
                }
            }
            Section("Add a command") {
                TextField("Name, e.g. standup", text: $name)
                TextField("What should \(Brand.name) do?", text: $prompt, axis: .vertical)
                Button("Add") {
                    store.customCommands.append(CustomCommand(name: name.trimmed, prompt: prompt.trimmed))
                    name = ""
                    prompt = ""
                }
                .disabled(name.trimmed.isEmpty || prompt.trimmed.isEmpty)
            }
        }
        .formStyle(.grouped)
    }
}
