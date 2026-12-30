// The Mac tab: its live screen, what Jarvis is doing now (approve or stop any of it), battery, spending,
// the "allow for 1 hour" switch and the connection.
import SwiftUI

struct MacView: View {
    @Environment(AppModel.self) private var app
    @State private var confirmUnpair = false
    @State private var editingHost = false
    @State private var host = ""
    @State private var openItem: NowItem?
    @State private var screenPaused = false
    @State private var screenUpdated: Date?
    /// Nil until loaded, or when the Mac is too old to have the list.
    @State private var always: [AlwaysAllowEntry]?

    var body: some View {
        NavigationStack {
            List {
                if app.offline && app.status != nil {
                    Section { OfflineBanner(saved: app.savedDate(OfflineCache.status)) }.listRowBackground(Color.clear)
                } else if let error = app.statusError {
                    Section { Text(error).foregroundStyle(Jv.amber) }
                }
                if let error = app.nowError {
                    Section { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(Jv.amber) }
                }
                Section {
                    LiveScreen(paused: screenPaused, updated: $screenUpdated)
                        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                } header: {
                    HStack {
                        SectionHeader("Screen")
                        Spacer()
                        Button { screenPaused.toggle() } label: { Image(systemName: screenPaused ? "play.fill" : "pause.fill") }
                            .accessibilityLabel(screenPaused ? "Resume the screen" : "Pause the screen")
                    }
                } footer: {
                    if let screenUpdated { Text("Updated \(Jv.time.string(from: screenUpdated)). Pinch to zoom, double-tap to reset.") }
                }
                .headerProminence(.increased)
                if let s = app.status {
                    Section {
                        HStack(spacing: 14) {
                            JarvisRing(mode: s.busy ? .working : .idle, size: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.name).font(.headline)
                                Text(s.busy || !s.nowItems.isEmpty ? "Working" : "Ready").font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let b = s.battery { BatteryBadge(battery: b) }
                        }
                        .padding(.vertical, 4)
                    }
                    if s.now != nil { Section {
                        let now = s.nowItems
                        if now.isEmpty {
                            Text("Nothing running").foregroundStyle(.secondary)
                        }
                        ForEach(now) { item in
                            Button { openItem = item } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: item.needsYou ? "hand.raised.fill" : item.icon)
                                        .frame(width: 22)
                                        .foregroundStyle(item.needsYou ? Jv.ink : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title).lineLimit(1)
                                        Text(item.needsYou ? "Needs you · \(item.approval?.text ?? item.step)" : item.step)
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                    Spacer(minLength: 0)
                                    if item.actionable {
                                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(!item.actionable)
                            .accessibilityElement(children: .combine)
                            .accessibilityHint(item.actionable ? "Opens approve and stop" : "")
                        }
                    } header: { SectionHeader("Now") }
                    .headerProminence(.increased) }
                    Section {
                        Toggle(isOn: Binding(get: { (s.allowUntil ?? .distantPast) > Date() }, set: { on in Task { await allow(on) } })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Allow for 1 hour")
                                Text(allowText(s.allowUntil)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .tint(Jv.ink)
                    } footer: {
                        Text("Lets ordinary changes (installs, builds) run without asking. Destructive commands still ask. Turning it on needs Face ID.")
                    }
                    if let always {
                        Section {
                            if always.isEmpty {
                                Text("Nothing yet").foregroundStyle(.secondary)
                            }
                            ForEach(always) { e in
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(e.label).lineLimit(2)
                                        if let added = e.added {
                                            Text("Since \(added.formatted(date: .abbreviated, time: .omitted))")
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    Spacer(minLength: 0)
                                    Button("Revoke") { Task { await revoke(e) } }
                                        .buttonStyle(.borderless)
                                        .accessibilityLabel("Stop always allowing \(e.label)")
                                }
                            }
                        } header: { SectionHeader("Always allowed") } footer: {
                            Text("These run without asking. Revoke one to be asked again.")
                        }
                        .headerProminence(.increased)
                    }
                    Section {
                        row("Spent today", Jv.money(s.today))
                        row("This month", Jv.money(s.month))
                        if s.budget > 0 {
                            VStack(alignment: .leading, spacing: 6) {
                                ProgressView(value: min(1, s.month / s.budget)).tint(Jv.ink)
                                Text("Monthly budget \(Jv.money(s.budget))").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } header: { SectionHeader("Spending") }
                    .headerProminence(.increased)
                }
                Section {
                    row("Mac address", app.pairing?.host ?? "–")
                    Button("Change address (e.g. Tailscale)") {
                        host = app.pairing?.host ?? ""
                        editingHost = true
                    }
                    Button("Unpair this iPhone") { confirmUnpair = true }
                } header: { SectionHeader("Connection") }
                .headerProminence(.increased)
            }
            .scrollContentBackground(.hidden)
            .background(Backdrop())
            .navigationTitle("Mac")
            .refreshable { await app.refreshStatus(); await loadAlways() }
            .task { await loadAlways() }
            .sheet(item: $openItem, onDismiss: { Task { await loadAlways() } }) { item in
                NowDetail(itemID: item.id)
                    .presentationDetents([.medium, .large])
            }
            .confirmationDialog("Unpair this iPhone?", isPresented: $confirmUnpair, titleVisibility: .visible) {
                Button("Unpair", role: .destructive) { app.unpair() }
            } message: {
                Text("You'll need to scan the code on the Mac again.")
            }
            .alert("Mac address", isPresented: $editingHost) {
                TextField("My-Mac.local or 100.x.y.z", text: $host)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Save") {
                    if var p = app.pairing, !host.isEmpty {
                        p.host = Pairing.normalize(host)
                        app.pair(p, keepChat: true)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Use the Mac's Tailscale address (100.x.y.z) to reach it away from home.")
            }
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k); Spacer(); Text(v).foregroundStyle(.secondary).monospacedDigit() }
    }

    private func allowText(_ until: Date?) -> String {
        guard let until, until > Date() else { return "Off" }
        return "On until \(Jv.time.string(from: until))"
    }

    private func loadAlways() async {
        guard let client = app.client else { return }
        do { always = try await client.alwaysAllowed() }
        catch JarvisError.notFound { always = nil }
        catch {}
    }

    /// Revoking makes Jarvis ask again, so it needs no Face ID.
    private func revoke(_ e: AlwaysAllowEntry) async {
        guard let client = app.client else { return }
        do {
            try await client.revokeAlwaysAllow(key: e.key)
            app.nowError = nil
            Haptics.tap()
        } catch {
            app.nowError = error.localizedDescription
        }
        await loadAlways()
    }

    private func allow(_ on: Bool) async {
        guard let client = app.client else { return }
        if on {
            switch await Auth.confirm("Allow \(Brand.name) to make changes for 1 hour") {
            case .allowed: break
            case .cancelled: return
            case .failed(let why): app.nowError = why; Haptics.warning(); return
            }
        }
        do {
            _ = try await client.allowForHour(on)
            app.nowError = nil
            Haptics.tap()
        } catch {
            app.nowError = error.localizedDescription
        }
        await app.refreshStatus()
    }
}

/// Battery level as iOS draws it, with what it's doing underneath.
struct BatteryBadge: View {
    let battery: Battery

    private var symbol: String {
        if battery.charging { return "battery.100percent.bolt" }
        switch battery.percent {
        case 88...: return "battery.100percent"
        case 63..<88: return "battery.75percent"
        case 38..<63: return "battery.50percent"
        case 13..<38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    private var detail: String {
        if battery.charging { return "Charging" }
        if !battery.onBattery { return "Plugged in" }
        guard let m = battery.minutesLeft else { return "On battery" }
        return m >= 60 ? "About \(m / 60) h left" : "\(m) min left"
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Label("\(battery.percent)%", systemImage: symbol)
                .font(.subheadline.weight(.semibold)).monospacedDigit()
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One running item: what it's doing, the step waiting for you, and Allow / Deny / Stop.
/// Follows the live status, so it updates (or says it finished) while open.
struct NowDetail: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let itemID: String
    @State private var working = false

    private var item: NowItem? { app.status?.nowItems.first { $0.id == itemID } }

    var body: some View {
        NavigationStack {
            List {
                if let item {
                    Section {
                        Text(item.title).font(.headline)
                        Text(item.step).foregroundStyle(.secondary)
                    }
                    if let a = item.approval {
                        Section {
                            Text(a.text).font(.body.weight(.medium))
                            if let d = a.detail, !d.isEmpty {
                                Text(d).font(.callout).foregroundStyle(.secondary)
                            }
                            if let key = a.alwaysKey {
                                HStack(spacing: 10) {
                                    if a.canGrant == true { action("Allow 1 hour", prominent: false) { await app.decide(item, .allowHour) } }
                                    action("Always allow", prominent: false) {
                                        app.nowError = await app.alwaysAllow(key: key, text: a.text)
                                        await app.refreshStatus()
                                    }
                                }
                                .listRowSeparator(.hidden)
                            }
                            HStack(spacing: 10) {
                                action("Deny", prominent: false) { await app.decide(item, .deny) }
                                if a.canGrant == true && a.alwaysKey == nil { action("Allow 1 hour", prominent: false) { await app.decide(item, .allowHour) } }
                                action("Allow", prominent: true) { await app.decide(item, .allow) }
                            }
                            .listRowSeparator(.hidden)
                        } header: { SectionHeader("Needs your approval") }
                        .headerProminence(.increased)
                    }
                    if let error = app.nowError {
                        Section { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(Jv.amber) }
                    }
                    Section {
                        Button("Stop this") { Task { working = true; await app.stop(item); working = false } }
                            .disabled(working)
                    } footer: {
                        Text("Allow asks for Face ID. Stopping ends it on the Mac; anything already done stays done.")
                    }
                } else {
                    Section { Text("This finished.").foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("On your Mac")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func action(_ title: String, prominent: Bool, _ run: @escaping @MainActor () async -> Void) -> some View {
        Button {
            Task { working = true; await run(); working = false }
        } label: {
            Text(title).font(.callout.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .tint(prominent ? Jv.ink : Color.black.opacity(0.06))
        .foregroundStyle(prominent ? Color.white : Color.primary)
        .disabled(working)
    }
}
