// Settings → Improve: suggestions Jarvis made from how it's used, and the lessons it learned.
import AppKit
import SwiftUI

struct ImproveView: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var learning = Learning.shared

    private var week: [UsageEvent] { store.events.filter { $0.date > Date().addingTimeInterval(-7 * 86400) } }
    private func count(_ k: String) -> Int { week.filter { $0.kind == k }.count }

    var body: some View {
        Form {
            SelfUpdateSection()
            LessonsSection()
            Section {
                Text("\(Brand.name) notes how you use it, on this Mac only: ratings, Shorter presses, errors, denied steps, the commands and apps you use. Once a week, or when you ask, it reflects on the patterns and proposes improvements. Nothing changes until you click Apply.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button(learning.reflecting ? "Reflecting…" : "Improve \(Brand.name) now") {
                        Task { await learning.reflect(manual: true) }
                    }
                    .disabled(learning.reflecting || store.events.isEmpty)
                    if learning.reflecting { ProgressView().controlSize(.small) }
                    Spacer()
                    Text(store.lastReflection.map { "Last reflected \($0.formatted(.relative(presentation: .named)))" } ?? "Not reflected yet")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("This week") {
                HStack(spacing: 22) {
                    stat("Questions", count("ask"))
                    stat("👍", count("thumbs_up"))
                    stat("👎", count("thumbs_down"))
                    stat("Shorter", count("shorter"))
                    stat("Errors", count("error") + count("tool_error"))
                    stat("Denied", count("denied"))
                }
            }
            Section("Suggestions") {
                let open = store.suggestions.filter { $0.status == .open }
                if open.isEmpty {
                    Text(store.events.count < 30 ? "Use \(Brand.name) for a few days, then click “Improve \(Brand.name) now”." : "No open suggestions.")
                        .foregroundStyle(.secondary)
                }
                ForEach(open) { s in row(s) }
            }
            let done = store.suggestions.filter { $0.status != .open }
            if !done.isEmpty {
                Section("Reviewed") {
                    ForEach(done.reversed().prefix(20)) { s in
                        HStack {
                            Text(s.kind.label).font(.caption).foregroundStyle(.secondary).frame(width: 80, alignment: .leading)
                            Text(s.title).strikethrough(s.status == .dismissed).lineLimit(1)
                            Spacer()
                            Text(s.status == .applied ? "Applied" : "Dismissed").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func stat(_ label: String, _ n: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(n)").font(.title3.weight(.semibold))
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func row(_ s: Suggestion) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(s.kind.label.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill((s.kind == .feature ? Color.purple : Color.accentColor).opacity(0.15)))
                Text(s.title).fontWeight(.semibold)
            }
            Text(s.evidence).font(.caption).foregroundStyle(.secondary)
            Text(s.kind == .command ? "/\(s.name): \(s.proposal)" : s.kind == .app_style ? "\(s.app): \(s.proposal)" : s.proposal)
                .textSelection(.enabled)
            HStack {
                if s.kind == .feature {
                    Button("Build it now") {
                        SelfUpdate.shared.start("\(s.title)\n\n\(s.proposal)\n\nWhy (from usage): \(s.evidence)")
                        learning.apply(s)
                    }
                    .disabled(SelfUpdate.shared.phase != .idle || SelfUpdate.claudePath == nil)
                    Button("Add to improvements.md") { learning.apply(s) }
                    Button("Copy for Claude Code") { learning.copyForClaudeCode(s) }
                } else {
                    Button("Apply") { learning.apply(s) }
                }
                Button("Dismiss") { learning.dismiss(s) }
            }
            .controlSize(.small)
        }
        .padding(.vertical, 4)
    }
}

/// What Jarvis learned from its own tasks. Each lesson is added to every new conversation.
struct LessonsSection: View {
    @ObservedObject var store = Store.shared
    @AppStorage("learnEachTask") private var on = true

    var body: some View {
        Section("Lessons from every task") {
            Toggle(isOn: $on) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Learn after every task")
                    Text("After a task that took steps or hit trouble, \(Brand.name) checks whether it really did what you wanted. If not, or if it took the long way, it writes itself a lesson for next time. Missing abilities become feature ideas below. Costs a fraction of a cent per task.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if store.lessons.isEmpty {
                Text("No lessons yet.").foregroundStyle(.secondary)
            }
            ForEach(store.lessons.sorted { $0.updated > $1.updated }) { l in
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(l.text)
                        Text([l.app, l.updated.formatted(.relative(presentation: .named)),
                              l.timesLearned > 1 ? "refined \(l.timesLearned - 1)×" : ""]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        store.lessons.removeAll { $0.id == l.id }
                        store.record("🗑", "Removed lesson: \(l.text.clipped(100))")
                    } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .help("Forget this lesson")
                }
            }
        }
    }
}
