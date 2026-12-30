// Past chats on the Mac, newest first; tap one to carry on where it left off.
import SwiftUI

struct PastChatsView: View {
    @Environment(AppModel.self) private var app
    let done: () -> Void
    @State private var chats: [PastChat] = []
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            List {
                if error != nil && !chats.isEmpty {
                    OfflineBanner(saved: app.savedDate(OfflineCache.chats)).listRowBackground(Color.clear)
                } else if let error { Text(error).foregroundStyle(Jv.amber) }
                ForEach(chats) { c in
                    Button {
                        Task { await app.chat.resume(c); done() }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(c.title).lineLimit(2)
                            if c.running == true {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.mini)
                                    Text("In progress").font(.caption.weight(.semibold)).foregroundStyle(Jv.ink)
                                }
                            } else {
                                Text("Finished · \(finishedTime(c.date)) · \(c.turns) messages").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .tint(.primary)
                }
            }
            .overlay {
                if loaded && chats.isEmpty && error == nil {
                    ContentUnavailableView("No past chats", systemImage: "clock", description: Text("Chats you have with \(Brand.name) show up here."))
                }
            }
            .navigationTitle("Past chats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: done) } }
            .refreshable { await load() }
            .task { await load() }
        }
    }

    private func load() async {
        if chats.isEmpty { chats = app.savedChats() }   // shown at once; the Mac's list replaces it
        guard let client = app.client else { return }
        do { chats = try await client.pastChats(); error = nil } catch { self.error = error.localizedDescription }
        loaded = true
    }

    /// Time of the last message: "3:42 PM" today, "Dec 9, 3:42 PM" before that.
    private func finishedTime(_ d: Date?) -> String {
        guard let d else { return "earlier" }
        return Calendar.current.isDateInToday(d) ? d.formatted(date: .omitted, time: .shortened)
            : d.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }
}

// MARK: - Voice: dictation into the box, and reading replies aloud
