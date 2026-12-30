// Improvement learning: Jarvis notes how it's used (on this Mac only), reflects on the patterns,
// and proposes improvements you approve — new rules, commands, app styles, memory, and feature ideas.
import AppKit
import Combine

struct UsageEvent: Codable {
    var date = Date()
    var kind: String    // ask, thumbs_up, thumbs_down, shorter, paste, copy, command, quick_action, error, denied, tool_error, routine_attention
    var detail: String
    var app: String
}

struct Suggestion: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case rule, command, app_style, memory, feature
        var label: String {
            switch self {
            case .rule: return "Rule"
            case .command: return "Command"
            case .app_style: return "App style"
            case .memory: return "Memory"
            case .feature: return "Feature idea"
            }
        }
    }
    enum Status: String, Codable { case open, applied, dismissed }

    var id = UUID()
    var kind: Kind
    var title: String
    var evidence: String
    var proposal: String
    var name: String
    var app: String
    var status = Status.open
    var created = Date()
}

@MainActor
final class Learning: ObservableObject {
    static let shared = Learning()
    @Published var reflecting = false
    private let store = Store.shared
    private var timer: Timer?

    /// Reflect automatically once a week when there's enough to learn from.
    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in
            MainActor.assumeIsolated { Learning.shared.maybeReflect() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { MainActor.assumeIsolated { self.maybeReflect() } }
    }

    private func maybeReflect() {
        let last = store.lastReflection ?? .distantPast
        let recent = store.events.filter { $0.date > last }.count
        guard Date().timeIntervalSince(last) > 7 * 86400, recent >= 30, Auth.available else { return }
        Task { await reflect(manual: false) }
    }

    func reflect(manual: Bool) async {
        guard !reflecting else { return }
        reflecting = true
        defer { reflecting = false }
        do {
            let found = try await Claude.complete(system: Self.system, user: digest(), maxTokens: 6000,
                                                  schema: Self.schema, effort: "medium")
            guard let data = found.data(using: .utf8),
                  let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let list = obj["suggestions"] as? [[String: Any]] else { throw JarvisError("Couldn't read the suggestions.") }
            let open = Set(store.suggestions.filter { $0.status != .dismissed }.map { $0.title.lowercased() })
            var added = 0
            for s in list {
                guard let k = Suggestion.Kind(rawValue: s["kind"] as? String ?? ""),
                      let title = s["title"] as? String, !open.contains(title.lowercased()) else { continue }
                store.suggestions.append(Suggestion(kind: k, title: title,
                                                    evidence: s["evidence"] as? String ?? "",
                                                    proposal: s["proposal"] as? String ?? "",
                                                    name: s["name"] as? String ?? "",
                                                    app: s["app"] as? String ?? ""))
                added += 1
            }
            store.lastReflection = Date()
            store.record("🌱", "Reflected on recent use: \(added) suggestion\(added == 1 ? "" : "s")")
            if added > 0 || manual {
                Mac.notify("\(Brand.name) has \(added) improvement idea\(added == 1 ? "" : "s")", "Review them in Settings → Improve.")
            }
        } catch {
            if manual { Mac.notify("\(Brand.name) couldn't reflect", error.localizedDescription) }
        }
    }

    func apply(_ s: Suggestion) {
        switch s.kind {
        case .rule: store.addRule(s.proposal)
        case .memory: store.addMemory(s.proposal)
        case .command:
            store.customCommands.append(CustomCommand(name: s.name.isEmpty ? s.title : s.name, prompt: s.proposal))
            store.record("⌘", "Added command /\(s.name)")
        case .app_style:
            store.appStyles.append(AppStyle(app: s.app, instruction: s.proposal))
            store.record("🎨", "Added writing style for \(s.app)")
        case .feature:
            appendToImprovementsFile(s)
        }
        set(s, .applied)
    }

    func dismiss(_ s: Suggestion) { set(s, .dismissed) }

    private func set(_ s: Suggestion, _ status: Suggestion.Status) {
        if let i = store.suggestions.firstIndex(where: { $0.id == s.id }) { store.suggestions[i].status = status }
    }

    /// Feature ideas go to docs/improvements.md in the Jarvis project folder, ready for Claude Code.
    var improvementsFile: URL {
        let project = SelfUpdate.project
        let base = FileManager.default.fileExists(atPath: project.path) ? project : store.dir
        return base == project ? project.appendingPathComponent("docs/improvements.md") : base.appendingPathComponent("IMPROVEMENTS.md")
    }

    private func appendToImprovementsFile(_ s: Suggestion) {
        let url = improvementsFile
        var text = (try? String(contentsOf: url, encoding: .utf8))
            ?? "# \(Brand.name) improvement ideas\n\nSuggested by \(Brand.name) from how it's actually used. Hand any of these to Claude Code to build.\n"
        text += "\n## \(s.title)\n_Added \(Date().formatted(date: .abbreviated, time: .omitted))_\n\n**Why (from usage):** \(s.evidence)\n\n**Proposal:** \(s.proposal)\n"
        try? text.write(to: url, atomically: true, encoding: .utf8)
        store.record("💡", "Feature idea saved: \(s.title)")
    }

    func copyForClaudeCode(_ s: Suggestion) {
        let text = "Improve \(Brand.name) (\((SelfUpdate.project.path as NSString).abbreviatingWithTildeInPath)):\(s.title)\n\nEvidence from usage: \(s.evidence)\n\nProposal: \(s.proposal)\n\nRead docs/system-and-features.md first."
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: What Claude sees when reflecting

    private func digest() -> String {
        let since = Date().addingTimeInterval(-30 * 86400)
        let events = store.events.filter { $0.date >= since }
        var counts: [String: Int] = [:]
        var apps: [String: Int] = [:]
        for e in events {
            counts[e.kind, default: 0] += 1
            if !e.app.isEmpty { apps[e.app, default: 0] += 1 }
        }
        let fmt = DateFormatter()
        fmt.dateFormat = "d MMM HH:mm"
        let recent = events.suffix(150).map { "[\(fmt.string(from: $0.date))] \($0.kind) · \($0.app) · \($0.detail.clipped(160))" }
        func list(_ xs: [String]) -> String { xs.isEmpty ? "(none)" : xs.map { "- " + $0 }.joined(separator: "\n") }
        return """
        Usage signals from the last 30 days (\(events.count) events).

        Counts by kind:
        \(list(counts.sorted { $0.value > $1.value }.map { "\($0.key): \($0.value)" }))

        Apps used with \(Brand.name):
        \(list(apps.sorted { $0.value > $1.value }.prefix(12).map { "\($0.key): \($0.value)" }))

        Recent events (oldest first):
        \(recent.joined(separator: "\n"))

        Already in place (don't suggest these again):
        Rules:
        \(list(store.rules.map(\.text)))
        Custom commands:
        \(list(store.customCommands.map { "/\($0.name): \($0.prompt.clipped(80))" }))
        App styles:
        \(list(store.appStyles.map { "\($0.app): \($0.instruction.clipped(80))" }))
        Memory:
        \(list(store.memories.map(\.text)))
        Earlier suggestions:
        \(list(store.suggestions.map { "\($0.title) (\($0.status.rawValue))" }))
        """
    }

    private static let system = """
    You improve \(Brand.name), a personal AI assistant for the Mac, from signals about how its one user actually uses it.
    \(Brand.name) already has: a glass bar over any app, quick actions on selected text, actions in apps with approval, memory, rules, past-chat search, web search, dictation and read-aloud, custom /commands, writing styles per app, blocked apps, routines (scheduled tasks, secretary mode), a lead finder, and usage tracking.

    Propose up to 8 concrete improvements, strongest evidence first. Kinds:
    - rule: a standing instruction that fixes a repeated pattern (e.g. many "shorter" presses → keep answers short). proposal = the rule text.
    - command: a /command for a prompt the user repeats. name = short lowercase name, proposal = the prompt.
    - app_style: how to write in an app where answers get corrected. app = app or site name, proposal = the style instruction.
    - memory: a lasting fact clearly implied by the signals. proposal = the fact.
    - feature: something the developer should build or fix, such as failures that keep happening or a need \(Brand.name) can't meet. proposal = what to build, concretely.
    Every suggestion must cite real evidence from the signals in `evidence` (counts, examples, apps). Don't invent patterns, don't repeat what's already in place, and suggest nothing when the evidence is thin. For kinds without a name or app, return an empty string for those fields.
    """

    private static let schema: [String: Any] = [
        "type": "object",
        "properties": [
            "suggestions": [
                "type": "array",
                "items": [
                    "type": "object",
                    "properties": [
                        "kind": ["type": "string", "enum": Suggestion.Kind.allCases.map(\.rawValue)],
                        "title": ["type": "string"],
                        "evidence": ["type": "string"],
                        "proposal": ["type": "string"],
                        "name": ["type": "string"],
                        "app": ["type": "string"],
                    ] as [String: Any],
                    "required": ["kind", "title", "evidence", "proposal", "name", "app"],
                    "additionalProperties": false,
                ] as [String: Any],
            ] as [String: Any],
        ] as [String: Any],
        "required": ["suggestions"],
        "additionalProperties": false,
    ]
}
