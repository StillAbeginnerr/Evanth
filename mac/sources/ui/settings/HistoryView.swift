// History: everything Jarvis did, newest first, with Undo where it can be undone.
import AppKit
import SwiftUI

struct HistoryView: View {
    @ObservedObject var store = Store.shared
    @State private var confirmClear = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Text("Everything \(Brand.name) did. Memory and rule changes can be undone here. For clicks, typing and pastes in other apps, use ⌘Z in that app. \(Brand.name) can also search this list and \(store.conversations.count) past conversations when you ask about earlier work. All of it stays on this Mac.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Clear history…") { confirmClear = true }
                    .disabled(store.history.isEmpty && store.conversations.isEmpty)
            }
            .padding(14)
            .confirmationDialog("Clear all past conversations and the action history?", isPresented: $confirmClear) {
                Button("Clear history", role: .destructive) { store.clearHistory() }
            } message: {
                Text("\(Brand.name) will no longer be able to look these up. Memory and rules are kept.")
            }
            List {
                if store.history.isEmpty { Text("Nothing yet.").foregroundStyle(.secondary) }
                ForEach(store.history.reversed()) { h in
                    HStack(alignment: .top) {
                        Text(h.icon)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.summary).strikethrough(h.undone).lineLimit(3)
                            Text(h.date.formatted(.relative(presentation: .named)))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if h.undo != nil {
                            if h.undone {
                                Text("Undone").font(.caption).foregroundStyle(.secondary)
                            } else {
                                Button("Undo") { store.undo(h) }.controlSize(.small)
                            }
                        }
                    }
                }
            }
        }
    }
}
