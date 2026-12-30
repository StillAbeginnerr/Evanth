// Settings → iPhone (Shortcuts): setting up the iCloud Drive relay.
import AppKit
import SwiftUI

struct PhoneRelaySection: View {
    @ObservedObject var relay = PhoneRelay.shared
    @State private var showSteps = false

    var body: some View {
        Section("iPhone") {
            Toggle(isOn: $relay.enabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Take requests from my iPhone")
                    Text("Through iCloud Drive › Jarvis, with Siri or a Shortcut. Your Mac must be awake with \(Brand.name) running. Follow-ups within 30 minutes continue the same chat; say “new” to start over.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .disabled(!PhoneRelay.iCloudAvailable)
            if !PhoneRelay.iCloudAvailable {
                Text("Turn on iCloud Drive in System Settings › Apple Account › iCloud first.").font(.caption).foregroundStyle(.orange)
            }
            if relay.enabled {
                HStack {
                    Text(relay.working ? "Working on a request from your iPhone…" :
                            relay.lastRequest.map { "Last request \($0.formatted(.relative(presentation: .named)))" } ?? "Waiting for your first request")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Show folder") { NSWorkspace.shared.open(PhoneRelay.root) }
                }
                Text("From your phone, \(Brand.name) answers questions, researches, reads apps and runs look-only commands. Anything that sends, posts, installs or deletes is held until you approve it at the Mac.")
                    .font(.caption).foregroundStyle(.secondary)
                DisclosureGroup("Set up the “Ask \(Brand.name)” Shortcut on iPhone (5 minutes)", isExpanded: $showSteps) {
                    Text(PhoneRelaySection.steps).font(.callout).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    static let steps = """
    In the Shortcuts app on your iPhone, tap +, name it “Ask \(Brand.name)”, and add:

    1. Ask for Input. Input type: Text. Prompt: What should \(Brand.name) do?
    2. Save File. File: Provided Input. Turn off “Ask Where to Save”. Folder: iCloud Drive › Jarvis › Requests.
    3. Repeat 20 times, and inside it:
         • Wait 3 seconds
         • Get File from Folder: iCloud Drive › Jarvis › Replies, File Path: reply.txt, “Error If Not Found” off
         • If File has any value:
              – Speak Text: File   (or Show Result: File)
              – Delete File: File, “Confirm Before Deleting” off
              – Stop This Shortcut
         • End If

    Run it from Siri (“Hey Siri, Ask \(Brand.name)”, then speak) or from the Home Screen (type, or tap the mic on the keyboard).
    """
}
