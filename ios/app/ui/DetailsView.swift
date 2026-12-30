// Details: read-only views of what Jarvis on the Mac remembers, its rules, what it did and its settings.
// Nothing here edits or deletes; changes stay on the Mac.
import SwiftUI

struct DetailsView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { MemoryDetail() } label: { Label("Memory", systemImage: "brain") }
                }
                Section {
                    NavigationLink { RulesDetail() } label: { Label("Rules", systemImage: "list.bullet.rectangle") }
                }
                Section {
                    NavigationLink { HistoryDetail() } label: { Label("History", systemImage: "clock") }
                }
                Section {
                    NavigationLink { SettingsDetail() } label: { Label("Settings", systemImage: "gearshape") }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Backdrop())
            .navigationTitle("Details")
        }
    }
}

/// Loads one thing from the Mac: a spinner while loading, a short line on failure, then the content.
private struct Loaded<T: Sendable, Content: View>: View {
    let title: String
    let fetch: @Sendable (JarvisClient) async throws -> T
    @ViewBuilder let content: (T) -> Content
    @Environment(AppModel.self) private var app
    @State private var value: T?
    @State private var error: String?

    var body: some View {
        Group {
            if let value {
                content(value)
            } else if let error {
                Text(error).font(.callout).foregroundStyle(Jv.secondary).padding()
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Backdrop())
        .navigationTitle(title)
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        guard let client = app.client else { error = JarvisError.notPaired.localizedDescription; return }
        do {
            value = try await fetch(client)
            error = nil
        } catch JarvisError.notFound {
            // An older Mac build without this route.
            if value == nil { self.error = "Update \(Brand.name) on your Mac to see this." }
        } catch {
            if value == nil { self.error = "Couldn't load. \(error.localizedDescription)" }
        }
    }
}

private struct MemoryDetail: View {
    var body: some View {
        Loaded(title: "Memory", fetch: { try await $0.memory() }) { items in
            List {
                if items.isEmpty { Text("\(Brand.name) hasn't remembered anything yet.").foregroundStyle(.secondary) }
                ForEach(items) { m in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(m.text)
                        if let d = m.created { Text(d, style: .date).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }
}

private struct RulesDetail: View {
    var body: some View {
        Loaded(title: "Rules", fetch: { try await $0.rules() }) { items in
            List {
                if items.isEmpty { Text("No rules yet.").foregroundStyle(.secondary) }
                ForEach(items) { r in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(r.text).foregroundStyle(r.enabled ? .primary : .secondary)
                        if !r.enabled { Text("Off").font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }
}

/// Saved on this iPhone, so it opens at once and still reads when the Mac is away.
private struct HistoryDetail: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let history = app.history
        Group {
            if history.items.isEmpty, let error = history.offline ? history.error : nil {
                Text(error).font(.callout).foregroundStyle(Jv.secondary).padding()
            } else if history.items.isEmpty, history.loading {
                ProgressView()
            } else {
                list(history)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Backdrop())
        .navigationTitle("History")
        .task { await history.refresh(app.client) }
        .refreshable { await history.refresh(app.client) }
    }

    private func list(_ history: HistoryStore) -> some View {
        List {
            if history.offline {
                Label("Offline, showing saved history", systemImage: "wifi.slash")
                    .font(.caption).foregroundStyle(Jv.secondary)
            }
            let items = history.items
            if items.isEmpty { Text("Nothing yet.").foregroundStyle(.secondary) }
            ForEach(items) { h in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(h.icon)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(h.summary).strikethrough(h.undone).foregroundStyle(h.undone ? .secondary : .primary)
                        if let d = h.date {
                            Text(d.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
    }
}

private struct SettingsDetail: View {
    var body: some View {
        Loaded(title: "Settings", fetch: { try await $0.settingsSummary() }) { s in
            List {
                Section {
                    row("Monthly budget", Jv.money(s.monthlyBudget))
                    row("Web search", s.webSearchOn ? "On" : "Off")
                    row("Quick actions", s.quickActionsOn ? "On" : "Off")
                }
                Section {
                    row("Blocked apps", s.blockedApps.isEmpty ? "None" : s.blockedApps.joined(separator: ", "))
                    row("Blocked words", "\(s.blockedWords)")
                    row("Always allowed", "\(s.alwaysAllowed)")
                }
                Section {
                    row("Memories", "\(s.memories)")
                    row("Rules", "\(s.rules)")
                    row("Routines", "\(s.routines)")
                    row("Custom commands", "\(s.customCommands)")
                    row("App styles", "\(s.appStyles)")
                }
            }
            .scrollContentBackground(.hidden)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        LabeledContent(label, value: value)
    }
}
