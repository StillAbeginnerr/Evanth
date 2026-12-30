// Jarvis gets better after every task: a quick review asks "did I actually do what the user wanted?"
// If not, or if it took a clumsy route, it writes one concrete lesson that is added to every future
// conversation. Missing abilities become feature ideas in Settings → Improve (build them with /update).
import Foundation

struct Lesson: Codable, Identifiable, Equatable {
    var id: String
    var text: String
    var app: String
    var keywords: String
    var created = Date()
    var updated = Date()
    var timesLearned = 1
}

struct TaskReview: Sendable {
    let met: String        // yes, partly, no
    let why: String
    let lesson: String
    let feature: String
}

@MainActor
enum Evolve {
    static var on: Bool { UserDefaults.standard.object(forKey: "learnEachTask") as? Bool ?? true }

    /// The lessons as a system-prompt section. Most recent first, at most 30.
    static func promptSection() -> String {
        let ls = Store.shared.lessons.sorted { $0.updated > $1.updated }.prefix(30)
        guard !ls.isEmpty else { return "" }
        return "## Lessons from your past tasks (apply them when a task is similar)\n"
            + ls.map { "- [\($0.id)]" + ($0.app.isEmpty ? "" : " (\($0.app))") + " \($0.text)" }.joined(separator: "\n")
    }

    /// Reviews one finished task. Cheap (Haiku, a few hundred tokens) and runs after the answer is shown.
    static func review(question: String, answer: String, log: [String], toolCalls: Int, app: String) async -> TaskReview? {
        guard on, Auth.available else { return nil }
        let store = Store.shared
        let existing = store.lessons.sorted { $0.updated > $1.updated }.prefix(40)
            .map { "[\($0.id)] (\($0.app)) \($0.text)" }.joined(separator: "\n")
        let facts = """
        User's request (in \(app)):
        \(question.clipped(1500))

        What \(Brand.name) did (\(toolCalls) tool calls):
        \(log.suffix(60).joined(separator: "\n").clipped(6000))

        \(Brand.name)'s final answer:
        \(answer.isEmpty ? "(none)" : answer.clipped(2000))

        Existing lessons:
        \(existing.isEmpty ? "(none)" : existing)
        """
        let system = """
        You review a task that \(Brand.name), an AI assistant that operates the user's Mac, just finished. Be strict and honest.
        1. met: did the result fully achieve what the user actually wanted? "yes", "partly" or "no". A polite answer that didn't do the job is "no".
        2. why: one short sentence.
        3. lesson: if the objective wasn't fully met, or \(Brand.name) wasted steps (wrong tool first, repeated failures, asked needlessly, gave up early), write ONE concrete instruction for next time, under 220 characters, imperative, specific to apps, controls, commands or approaches that work or fail ("In Notes, use cmd+n then type_text; set_text on the body fails"). Empty if it went well. Never a fact about the user (that belongs in memory), never vague advice like "be careful".
        4. replaces: if an existing lesson covers the same situation, its id (your lesson becomes the improved version); else empty.
        5. feature: if the task can't be done well because \(Brand.name) lacks an ability (a tool, an integration), one line describing what to build; else empty.
        """
        let schema: [String: Any] = [
            "type": "object",
            "properties": [
                "met": ["type": "string", "enum": ["yes", "partly", "no"]],
                "why": ["type": "string"],
                "lesson": ["type": "string"],
                "keywords": ["type": "string", "description": "3-6 words naming the kind of task"],
                "replaces": ["type": "string"],
                "feature": ["type": "string"],
            ] as [String: Any],
            "required": ["met", "why", "lesson", "keywords", "replaces", "feature"],
            "additionalProperties": false,
        ]
        guard let raw = try? await Claude.complete(system: system, user: facts, maxTokens: 800, schema: schema),
              let data = raw.data(using: .utf8),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let r = TaskReview(met: j["met"] as? String ?? "yes", why: (j["why"] as? String ?? "").trimmed,
                           lesson: (j["lesson"] as? String ?? "").trimmed, feature: (j["feature"] as? String ?? "").trimmed)
        store.logEvent("task_review", "\(r.met): \(r.why.clipped(120))", app: app)

        if !r.lesson.isEmpty {
            let replaces = (j["replaces"] as? String ?? "").trimmed
            let keywords = (j["keywords"] as? String ?? "").trimmed
            if let i = store.lessons.firstIndex(where: { $0.id == replaces }) {
                store.lessons[i].text = r.lesson.clipped(260)
                store.lessons[i].keywords = keywords
                store.lessons[i].updated = Date()
                store.lessons[i].timesLearned += 1
                store.record("🎓", "Improved lesson \(replaces): \(r.lesson.clipped(140))")
            } else {
                let n = (store.lessons.compactMap { Int($0.id.dropFirst()) }.max() ?? 0) + 1
                store.lessons.append(Lesson(id: "l\(n)", text: r.lesson.clipped(260), app: app, keywords: keywords))
                if store.lessons.count > 120 {   // forget the stalest, never the recent ones
                    store.lessons.sort { $0.updated > $1.updated }
                    store.lessons.removeLast(store.lessons.count - 120)
                }
                store.record("🎓", "Learned: \(r.lesson.clipped(140))")
            }
        }
        if !r.feature.isEmpty,
           !store.suggestions.contains(where: { $0.kind == .feature && $0.title.lowercased() == r.feature.lowercased() }) {
            store.suggestions.append(Suggestion(kind: .feature, title: r.feature.clipped(120),
                                                evidence: "From a task in \(app): \(question.clipped(100)) — \(r.why.clipped(140))",
                                                proposal: r.feature, name: "", app: app))
        }
        return r
    }
}
