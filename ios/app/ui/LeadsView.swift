// Leads the Mac's lead finder routine saved, shown as a section of the Routines tab.
// You read the post, copy the drafted reply and send it yourself.
import SwiftUI

struct LeadsSection: View {
    let leads: [Lead]
    let changed: () async -> Void
    @State private var filter = "Open"

    private var shown: [Lead] {
        switch filter {
        case "Open": return leads.filter { $0.status == Lead.Status.new.rawValue || $0.status == Lead.Status.contacted.rawValue }
        case "All": return leads
        default: return leads.filter { $0.status == filter }
        }
    }

    var body: some View {
        Section {
            Picker("Show", selection: $filter) {
                ForEach(["Open", "Replied", "All"], id: \.self) { Text($0) }
            }
            .pickerStyle(.segmented)
            if shown.isEmpty {
                Text("No leads here. Run the Lead finder routine, or ask \(Brand.name) to “find 10 leads”.").foregroundStyle(.secondary)
            }
            ForEach(shown) { lead in
                NavigationLink { LeadDetail(lead: lead, changed: changed) } label: { LeadRow(lead: lead) }
            }
        } header: { SectionHeader("Leads") }
        .headerProminence(.increased)
    }
}

struct LeadRow: View {
    let lead: Lead
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(lead.handle).fontWeight(.medium)
                Text(lead.platform).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(String(repeating: "●", count: max(0, min(5, lead.fit))) + String(repeating: "○", count: max(0, 5 - lead.fit)))
                    .font(.caption2).foregroundStyle(Jv.ink)
                    .accessibilityLabel("Fit \(lead.fit) of 5")
            }
            Text("“\(lead.quote)”").font(.callout).foregroundStyle(.secondary).lineLimit(2)
            Text(lead.status).font(.caption).foregroundStyle(lead.status == "New" ? Jv.ink : .secondary)
        }
    }
}

struct LeadDetail: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    let lead: Lead
    let changed: () async -> Void
    @State private var status: String = ""
    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    CardLabel(text: "Their words", trailing: lead.postDate.isEmpty ? lead.platform : "\(lead.platform) · \(lead.postDate)")
                    Text("“\(lead.quote)”").textSelection(.enabled)
                    if let url = URL(string: lead.url) {
                        Button { openURL(url) } label: { Label("Open the post", systemImage: "arrow.up.right.square") }
                            .foregroundStyle(Jv.ink)
                    }
                }
                .padding(16).card()

                VStack(alignment: .leading, spacing: 8) {
                    CardLabel(text: "Why it fits", trailing: "\(lead.fit) of 5")
                    Text(lead.why)
                }
                .padding(16).card()

                VStack(alignment: .leading, spacing: 10) {
                    CardLabel(text: "Drafted reply")
                    Text(lead.message).textSelection(.enabled)
                    Button {
                        UIPasteboard.general.string = lead.message
                        copied = true
                        Haptics.success()
                    } label: {
                        Label(copied ? "Copied" : "Copy reply", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent).tint(Jv.ink).foregroundStyle(.white)
                    Text("You send every message yourself. \(Brand.name) never posts or DMs.").font(.caption).foregroundStyle(.secondary)
                }
                .padding(16).card()

                VStack(alignment: .leading, spacing: 10) {
                    CardLabel(text: "Status")
                    Picker("Status", selection: $status) {
                        ForEach(Lead.Status.allCases, id: \.rawValue) { Text($0.rawValue).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(16).card()
            }
            .padding()
        }
        .background(Backdrop())
        .navigationTitle(lead.handle)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { status = lead.status }
        .onChange(of: status) { old, new in
            guard !old.isEmpty, old != new, let s = Lead.Status(rawValue: new), let client = app.client else { return }
            Task {
                try? await client.setLead(lead.id, status: s)
                Haptics.tap()
                await changed()
            }
        }
    }
}
