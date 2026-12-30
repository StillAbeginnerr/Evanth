// One-shot Claude call (no tools, no streaming), used by quick actions, briefings and reviews.
import AppKit

enum Claude {
    static func complete(system: String, user: String, maxTokens: Int = 4000,
                         schema: [String: Any]? = nil, effort: String = "low") async throws -> String {
        guard let auth = await Auth.header() else { throw JarvisError(Auth.missing) }
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        req.httpMethod = "POST"
        req.timeoutInterval = 120
        req.setValue(auth.value, forHTTPHeaderField: auth.field)
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        let body: [String: Any] = [
            "model": modelID,
            "max_tokens": maxTokens,
            "system": system,
            "messages": [["role": "user", "content": user]],
            "output_config": schema.map { ["effort": effort, "format": ["type": "json_schema", "schema": $0] as [String: Any]] }
                ?? ["effort": effort],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
            let msg = (json["error"] as? [String: Any])?["message"] as? String ?? "unknown error"
            switch http.statusCode {
            case 401: throw JarvisError("Your API key was rejected. Check it in Settings.")
            case 429: throw JarvisError("Rate limited. Try again in a moment.")
            case 529: throw JarvisError("Claude is overloaded right now.")
            default: throw JarvisError("Claude API error \(http.statusCode): \(msg)" + ([400, 404].contains(http.statusCode) ? customModelHint : ""))
            }
        }
        if let u = json["usage"] as? [String: Any] {
            await Store.shared.recordUsage(input: u["input_tokens"] as? Int ?? 0, output: u["output_tokens"] as? Int ?? 0,
                                           cacheRead: u["cache_read_input_tokens"] as? Int ?? 0,
                                           cacheWrite: u["cache_creation_input_tokens"] as? Int ?? 0)
        }
        if json["stop_reason"] as? String == "refusal" { throw JarvisError("Claude declined this request.") }
        let text = ((json["content"] as? [[String: Any]]) ?? [])
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
        guard !text.trimmed.isEmpty else { throw JarvisError("Claude returned no text.") }
        return text.trimmed
    }
}
