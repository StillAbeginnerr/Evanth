// Routines on the Mac: run one now, read what recent runs found, and work through the leads the lead finder saved.
import SwiftUI

struct RoutinesView: View {
    @Environment(AppModel.self) private var app
    @State private var routines: [Routine] = []
    @State private var runs: [RoutineRun] = []
    @State private var leads: [Lead] = []
    @State private var error: String?
    @State private var started: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                if let error { Section { Text(error).foregroundStyle(Jv.amber) } }
                Section {
                    if routines.isEmpty { Text("No routines yet. Add them in \(Brand.name) → Settings → Routines on the Mac.").foregroundStyle(.secondary) }
                    ForEach(routines) { r in
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(r.name).fontWeight(.medium).foregroundStyle(r.enabled ? .primary : .secondary)
                                Text(subtitle(r)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if r.running || started.contains(r.id) {
                                JarvisRing(mode: .working, size: 18)
                            } else {
                                Button("Run") { Task { await run(r) } }
                                    .buttonStyle(.bordered).tint(Jv.ink)
                            }
                        }
                    }
                } header: { SectionHeader("Routines") }
                .headerProminence(.increased)
                Section {
                    if runs.isEmpty { Text("Nothing has run yet.").foregroundStyle(.secondary) }
                    ForEach(runs) { run in
                        NavigationLink {
                            ScrollView {
                                Text(Jv.markdown(run.result)).textSelection(.enabled).padding().frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .navigationTitle(run.name)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    if run.needsAttention { Image(systemName: "bell.badge.fill").foregroundStyle(Jv.amber) }
                                    Text(run.name).fontWeight(.medium)
                                    Spacer()
                                    Text(Jv.relative(run.finished)).font(.caption).foregroundStyle(.secondary)
                                }
                                Text(Jv.markdown(run.result)).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                } header: { SectionHeader("Recent results") }
                .headerProminence(.increased)
                LeadsSection(leads: leads) { await load() }
            }
            .scrollContentBackground(.hidden)
            .background(Backdrop())
            .navigationTitle("Routines")
            .refreshable { await load() }
            .task {
                // Keep it fresh while the tab is open, so running routines settle on their own.
                while !Task.isCancelled {
                    await load()
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                }
            }
        }
    }

    private func subtitle(_ r: Routine) -> String {
        var s = r.schedule
        if r.usesApps { s += " · uses apps" }
        if r.secretary { s += " · secretary" }
        if !r.enabled { s += " · off" }
        else if let next = r.nextRun { s += " · next \(Jv.relative(next))" }
        return s
    }

    private func run(_ r: Routine) async {
        guard let client = app.client else { return }
        do {
            try await client.run(routine: r.id)
            started.insert(r.id)
            Haptics.success()
            await load()
        } catch { self.error = error.localizedDescription }
    }

    private func load() async {
        guard let client = app.client else { return }
        do {
            async let rs = client.routines()
            async let ru = client.runs()
            async let ls = client.leads()
            (routines, runs) = try await (rs, ru)
            if let l = try? await ls { leads = l }   // leads are optional; their failure doesn't hide routines
            started = started.filter { id in !(routines.first { $0.id == id }.map { !$0.running } ?? true) }
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
