// Settings → Leads: early users the lead finder saved, with the drafted reply and a status.
import AppKit
import SwiftUI

struct LeadsView: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var routines = Routines.shared
    @State private var filter: Lead.Status? = .new

    private var finder: Routine? { store.routines.first { $0.name == "Lead finder" } }

    private var shown: [Lead] {
        store.leads
            .filter { filter == nil || $0.status == filter }
            .sorted { $0.fit != $1.fit ? $0.fit > $1.fit : $0.found > $1.found }
    }

    var body: some View {
        Form {
            Section("Who are your ideal early users?") {
                TextField("Describe your product and the people who need it", text: $store.leadProfile, axis: .vertical)
                    .lineLimit(5...12)
                Text("\(Brand.name) searches public posts for people describing this problem, saves the best matches and drafts a personal reply. You send every message yourself: it never posts or DMs, and it never collects emails or phone numbers.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    let running = finder.map { routines.running.contains($0.id) } ?? false
                    Button(running ? "Searching…" : "Find leads now") { runFinder() }
                        .disabled(running)
                    if let f = finder {
                        Text("\(f.scheduleText) · \(f.enabled ? "on" : "paused")").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Button("Search every weekday at 10:00") { _ = ensureFinder() }
                    }
                    Spacer()
                    Text("About $0.10–0.20 per search run").font(.caption).foregroundStyle(.secondary)
                }
            }

            Section {
                Picker("Show", selection: $filter) {
                    Text("All (\(store.leads.count))").tag(Lead.Status?.none)
                    ForEach(Lead.Status.allCases, id: \.self) { s in
                        Text("\(s.rawValue) (\(store.leads.filter { $0.status == s }.count))").tag(Lead.Status?.some(s))
                    }
                }
                .pickerStyle(.segmented)
                if shown.isEmpty {
                    Text(store.leads.isEmpty ? "No leads yet. Click “Find leads now”." : "Nothing here.")
                        .foregroundStyle(.secondary)
                }
                ForEach(shown) { lead in row(lead) }
            } header: {
                HStack {
                    Text("Leads")
                    Spacer()
                    Button("Export CSV…") { exportCSV() }.disabled(store.leads.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func row(_ lead: Lead) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach(1...5, id: \.self) { i in
                        Circle().fill(i <= lead.fit ? Color.accentColor : Color.secondary.opacity(0.25)).frame(width: 7, height: 7)
                    }
                }
                .accessibilityLabel("Fit \(lead.fit) of 5")
                Text(lead.handle).fontWeight(.semibold)
                Text("· \(lead.platform)").foregroundStyle(.secondary)
                if let d = lead.postDate { Text("· \(d)").foregroundStyle(.secondary) }
                Spacer()
                Picker("", selection: Binding(get: { lead.status }, set: { setStatus(lead, $0) })) {
                    ForEach(Lead.Status.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden()
                .frame(width: 130)
            }
            Text("“\(lead.quote)”").italic().lineLimit(4).textSelection(.enabled)
            Text(lead.why).font(.caption).foregroundStyle(.secondary)
            DisclosureGroup("Draft reply") {
                Text(lead.message).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 10) {
                Button("Open post") { if let u = URL(string: lead.url) { NSWorkspace.shared.open(u) } }
                Button("Copy reply") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(lead.message, forType: .string)
                }
                Spacer()
                Button { store.leads.removeAll { $0.id == lead.id } } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Delete lead \(lead.handle)")
            }
            .controlSize(.small)
        }
        .padding(.vertical, 6)
    }

    private func setStatus(_ lead: Lead, _ s: Lead.Status) {
        if let i = store.leads.firstIndex(where: { $0.id == lead.id }) { store.leads[i].status = s }
    }

    /// The Lead finder routine, created from its template if you don't have one yet.
    private func ensureFinder() -> Routine? {
        if let f = finder { return f }
        guard var t = Routine.templates.first(where: { $0.name == "Lead finder" }) else { return nil }
        t.id = UUID()
        t.nextRun = t.next(after: Date())
        store.routines.append(t)
        return t
    }

    private func runFinder() {
        if let f = ensureFinder() { routines.run(f) }
    }

    private func exportCSV() {
        func cell(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var csv = "status,fit,handle,platform,url,post_date,quote,why,draft_reply,found\n"
        for l in store.leads {
            csv += [l.status.rawValue, String(l.fit), l.handle, l.platform, l.url, l.postDate ?? "", l.quote, l.why, l.message,
                    l.found.formatted(.iso8601)].map(cell).joined(separator: ",") + "\n"
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(Brand.name.lowercased())-leads.csv"
        if panel.runModal() == .OK, let url = panel.url { try? csv.write(to: url, atomically: true, encoding: .utf8) }
    }
}
