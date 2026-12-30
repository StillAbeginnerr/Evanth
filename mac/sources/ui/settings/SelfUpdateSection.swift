// Settings → Improve → Update Jarvis itself: describe a change, review the diff, install or undo.
import AppKit
import SwiftUI

struct SelfUpdateSection: View {
    @ObservedObject var updater = SelfUpdate.shared
    @State private var draft = ""
    @State private var showDiff = false

    var body: some View {
        Section("Update \(Brand.name) itself") {
            Text("Describe a change and Claude Code (from your terminal) edits \(Brand.name)'s source in \(SelfUpdate.project.path). It uses your Claude Code sign-in (your subscription). It can only read and edit files there and run a compile check, and each update is capped at $15 of usage. \(Brand.name) checks it compiles and shows you the changes; nothing is installed until you click Install, and you can undo it.")
                .font(.caption).foregroundStyle(.secondary)

            switch updater.phase {
            case .idle:
                TextField("e.g. Add a button to the bar that copies the last answer as Markdown", text: $draft, axis: .vertical)
                    .lineLimit(2...6)
                HStack {
                    Button("Build it") { updater.start(draft) }
                        .disabled(draft.trimmed.isEmpty || SelfUpdate.claudePath == nil)
                    if SelfUpdate.claudePath == nil {
                        Text("Claude Code not found").font(.caption).foregroundStyle(.orange)
                    }
                    Spacer()
                    if let last = updater.lastInstalled {
                        Text("Last update: \(last.summary)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Button("Undo update") { updater.undoLast() }
                    }
                }
            case .working(let what):
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(what)
                        Text("“\(updater.request.clipped(90))”").font(.caption).foregroundStyle(.secondary)
                        if let s = updater.started {
                            TimelineView(.periodic(from: .now, by: 5)) { _ in
                                Text("\(Int(Date().timeIntervalSince(s) / 60)) min so far · usually 2–10 minutes")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Spacer()
                    Button("Cancel") { updater.cancel() }
                }
            case .ready(let summary, let stat, let diff):
                VStack(alignment: .leading, spacing: 8) {
                    Label("Ready to install", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                    Text(md(summary.isEmpty ? "Changes are ready." : summary)).textSelection(.enabled)
                    Text(stat).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                    DisclosureGroup("View all changes", isExpanded: $showDiff) {
                        ScrollView {
                            Text(diff.clipped(60_000)).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 260)
                    }
                    HStack {
                        Button("Install & restart") { updater.install() }.keyboardShortcut(.defaultAction)
                        Button("Discard") { updater.discard() }
                    }
                }
            case .failed(let message):
                VStack(alignment: .leading, spacing: 8) {
                    Label("Update didn't go through", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(message).font(.caption).textSelection(.enabled)
                    Button("OK") { updater.phase = .idle }
                }
            }
        }
    }
}
