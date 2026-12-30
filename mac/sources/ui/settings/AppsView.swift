// Settings → Apps: writing style per app, blocked apps and blocked words.
import AppKit
import SwiftUI

struct AppsView: View {
    @ObservedObject var store = Store.shared
    @State private var styleApp = ""
    @State private var styleText = ""
    @State private var newBlockedApp = ""
    @State private var newBlockedWord = ""

    var body: some View {
        Form {
            Section("Writing style per app") {
                Text("Built in: email apps and Gmail get full, polite emails; Slack, Messages and WhatsApp get short casual messages; Cursor, Xcode and Terminal get precise code; X posts stay under 280 characters; LinkedIn stays professional; Notes and Docs get clear prose. Add your own to override them.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach($store.appStyles) { $s in
                    HStack(alignment: .top) {
                        TextField("App or site", text: $s.app).frame(width: 140)
                        TextField("How \(Brand.name) should write there", text: $s.instruction, axis: .vertical)
                        Button { store.appStyles.removeAll { $0.id == s.id } } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Delete style for \(s.app)")
                    }
                }
                HStack(alignment: .top) {
                    TextField("App or site, e.g. Slack", text: $styleApp).frame(width: 140)
                    TextField("e.g. Lowercase, friendly, use emoji sparingly", text: $styleText, axis: .vertical)
                    Button("Add") {
                        store.appStyles.append(AppStyle(app: styleApp.trimmed, instruction: styleText.trimmed))
                        styleApp = ""
                        styleText = ""
                    }
                    .disabled(styleApp.trimmed.isEmpty || styleText.trimmed.isEmpty)
                }
            }
            Section("Always allowed") {
                Text("These exact actions run without asking. You add them from the \(Brand.name) iPhone app with Face ID; paying, deleting, sending and posting always ask.")
                    .font(.caption).foregroundStyle(.secondary)
                if store.alwaysAllowed.isEmpty {
                    Text("Nothing yet.").foregroundStyle(.secondary)
                }
                ForEach(store.alwaysAllowed, id: \.key) { e in
                    HStack {
                        Text(e.label).lineLimit(2)
                        Spacer()
                        Button { store.revokeAlwaysAllowed(e.key) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Stop always allowing \(e.label)")
                    }
                }
            }
            Section("Blocked apps") {
                Text("\(Brand.name) never reads, looks at or acts in these apps, and quick actions don't appear there.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(store.blockedApps, id: \.self) { a in
                    HStack {
                        Text(a)
                        Spacer()
                        Button { store.blockedApps.removeAll { $0 == a } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Unblock \(a)")
                    }
                }
                HStack {
                    TextField("App name, e.g. My Bank", text: $newBlockedApp)
                    Button("Block") {
                        store.blockedApps.append(newBlockedApp.trimmed)
                        newBlockedApp = ""
                    }
                    .disabled(newBlockedApp.trimmed.isEmpty)
                }
            }
            Section("Blocked words in window titles") {
                Text("Also blocks any window or browser tab whose title contains one of these words, e.g. a banking website in Chrome.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(store.blockedWords, id: \.self) { w in
                    HStack {
                        Text(w)
                        Spacer()
                        Button { store.blockedWords.removeAll { $0 == w } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(w)")
                    }
                }
                HStack {
                    TextField("Word, e.g. hdfc", text: $newBlockedWord)
                    Button("Block") {
                        store.blockedWords.append(newBlockedWord.trimmed.lowercased())
                        newBlockedWord = ""
                    }
                    .disabled(newBlockedWord.trimmed.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
    }
}
