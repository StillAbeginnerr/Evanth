// Talks to the Jarvis app on the Mac: JSON under /api/, plus /ask for one-shot spoken answers.
// Newer Macs: HTTPS on the TLS port, pinned to the certificate fingerprint from the pairing code, and every request
// signed with the access code (the code never travels). Older Macs: the plain port with the access code header.
import Foundation
import Security

enum JarvisError: LocalizedError, Equatable {
    case notPaired
    case unreachable(String)
    case wrongCode
    case wrongCertificate
    case busy
    case notFound
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notPaired: return "Not paired with a Mac yet."
        case .unreachable(let host): return "Can't reach \(host). Is the Mac awake, with \(Brand.name) running and “Answer my iPhone directly” on? Away from home, use Tailscale."
        case .wrongCode: return "The access code was rejected. Scan the pairing code in \(Brand.name) → Settings → iPhone again."
        case .wrongCertificate: return "This isn't the Mac you paired with (its certificate changed). If you reinstalled \(Brand.name) on the Mac, scan its pairing code again."
        case .busy: return "\(Brand.name) is still working on the last message."
        case .notFound: return "\(Brand.name) on the Mac doesn't know that any more (it may have restarted)."
        case .server(let m): return m
        }
    }
}

/// The Mac tab's screen fetch result: a new picture, or "same as last time" (nothing to download).
enum ScreenFrame: Sendable {
    case image(Data, etag: String?)
    case unchanged
}

final class JarvisClient: Sendable {
    let pairing: Pairing
    private let pinning: Pinning
    private let session: URLSession

    /// The certificate fingerprint seen on the last connection (for pairing by hand: trust on first use).
    var seenFingerprint: String? { pinning.seen }

    init(pairing: Pairing) {
        self.pairing = pairing
        pinning = Pinning(expected: pairing.fingerprint)
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.waitsForConnectivity = false
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: c, delegate: pinning, delegateQueue: nil)
    }

    deinit { session.finishTasksAndInvalidate() }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            let s = try dec.singleValueContainer().decode(String.self)
            if let date = plainDate.date(from: s) ?? fractionalDate.date(from: s) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: dec.codingPath, debugDescription: "Bad date \(s)"))
        }
        return d
    }()

    // Made once, not for every date: long lists (history, past chats) decoded slowly.
    // Safe to share: ISO8601DateFormatter is thread-safe and these are never changed after setup.
    private nonisolated(unsafe) static let plainDate = ISO8601DateFormatter()
    private nonisolated(unsafe) static let fractionalDate: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    // MARK: Raw request

    func raw(_ method: String, _ path: String, body: Data? = nil, headers extra: [String: String] = [:],
             timeout: TimeInterval = 20) async throws -> (Data, HTTPURLResponse) {
        guard let base = pairing.baseURL, let url = URL(string: path, relativeTo: base) else { throw JarvisError.notPaired }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = method
        if pairing.usesTLS {
            for (k, v) in Signing.headers(token: pairing.token, method: method, target: path, body: body ?? Data()) {
                req.setValue(v, forHTTPHeaderField: k)
            }
        } else {
            req.setValue(pairing.token, forHTTPHeaderField: "X-Jarvis-Token")   // older Macs: plain port only
        }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        for (k, v) in extra { req.setValue(v, forHTTPHeaderField: k) }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch let e as URLError {
            // A rejected certificate cancels the connection, so check it before passing cancellations on.
            if pinning.rejected { throw JarvisError.wrongCertificate }
            if e.code == .cancelled { throw e }
            throw JarvisError.unreachable(pairing.host)
        }
        let http = response as? HTTPURLResponse ?? HTTPURLResponse()
        switch http.statusCode {
        case 200..<300, 304: return (data, http)
        case 401: throw JarvisError.wrongCode
        case 404: throw JarvisError.notFound
        case 409:
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw msg.map(JarvisError.server) ?? JarvisError.busy
        default:
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
                ?? String(data: data, encoding: .utf8) ?? "Error \(http.statusCode)"
            throw JarvisError.server(msg)
        }
    }

    private func get<T: Decodable>(_ path: String, as: T.Type = T.self, timeout: TimeInterval = 20) async throws -> T {
        let data = try await raw("GET", path, timeout: timeout).0
        let value = try Self.decoder.decode(T.self, from: data)
        OfflineCache.keep(data, for: path)   // only status, Today, the chat list and chats are kept
        return value
    }

    /// Reads that run at launch or in a poll give up fast, so a missing Mac never holds the app.
    static let quick: TimeInterval = 5

    @discardableResult
    private func post(_ path: String, _ json: [String: Any] = [:], timeout: TimeInterval = 20) async throws -> Data {
        let body = try JSONSerialization.data(withJSONObject: json)
        return try await raw("POST", path, body: body, timeout: timeout).0
    }

    // MARK: Endpoints

    func status() async throws -> MacStatus { try await get("/api/status", timeout: Self.quick) }

    /// Read-only: today's events and reminders from the Mac.
    func briefing() async throws -> Briefing { try await get("/api/briefing") }

    /// Sends a message. Pass `chatId` to continue a chat; omit it to start one. Returns the chat id.
    func send(_ text: String, chatId: String?, attachments: [Attachment] = []) async throws -> String {
        var body: [String: Any] = ["text": text]
        if let chatId { body["chatId"] = chatId }
        if !attachments.isEmpty {
            body["attachments"] = attachments.map { ["name": $0.name, "data": $0.data.base64EncodedString()] }
        }
        // Photos and PDFs can be megabytes: give the upload time, especially over Tailscale.
        let timeout: TimeInterval = attachments.isEmpty ? 20 : 180
        return try Self.decoder.decode(ChatStart.self, from: try await post("/api/chat", body, timeout: timeout)).chatId
    }

    func chat(_ id: String) async throws -> ChatState { try await get("/api/chat/\(id)", timeout: Self.quick) }

    enum Decision: String, Sendable { case allow, allowHour, deny }
    func decide(chat: String, item: String, _ d: Decision) async throws {
        try await post("/api/chat/\(chat)/decide", ["itemId": item, "decision": d.rawValue])
    }
    func stop(chat: String) async throws { try await post("/api/chat/\(chat)/stop") }
    func newChat(chat: String) async throws { try await post("/api/chat/\(chat)/new") }
    func rate(chat: String, item: String, value: Int) async throws {
        try await post("/api/chat/\(chat)/rate", ["itemId": item, "value": value])
    }

    /// Approve, deny or stop anything running on the Mac (a Mac chat, a routine, a background task). Newer Macs only.
    func decide(now id: String, item: String, _ d: Decision) async throws {
        try await post("/api/now/\(id)/decide", ["itemId": item, "decision": d.rawValue])
    }
    func stop(now id: String) async throws { try await post("/api/now/\(id)/stop") }

    /// Completions after `since` (nil: only the latest number). Nil if the Mac is older and has no feed.
    func events(since: Int?) async throws -> EventsFeed? {
        do { return try await get(since.map { "/api/events/\($0)" } ?? "/api/events", timeout: Self.quick) }
        catch JarvisError.notFound { return nil }
    }

    func pastChats() async throws -> [PastChat] { try await get("/api/chats") }
    func resume(_ conversation: String) async throws -> String {
        try Self.decoder.decode(ChatStart.self, from: try await post("/api/chats/\(conversation)/resume")).chatId
    }

    func routines() async throws -> [Routine] { try await get("/api/routines") }
    func run(routine: String) async throws { try await post("/api/routines/\(routine)/run") }
    func runs() async throws -> [RoutineRun] { try await get("/api/runs") }

    func leads() async throws -> [Lead] { try await get("/api/leads") }
    func setLead(_ id: String, status: Lead.Status) async throws {
        try await post("/api/leads/\(id)", ["status": status.rawValue])
    }

    // Read-only views for the Details tab.
    func memory() async throws -> [MemoryEntry] { try await get("/api/memory") }
    func rules() async throws -> [RuleEntry] { try await get("/api/rules") }
    func history() async throws -> [HistoryItem] { try await get("/api/history", timeout: Self.quick) }
    func settingsSummary() async throws -> SettingsSummary { try await get("/api/settings-summary") }

    func allowForHour(_ on: Bool) async throws -> Date? {
        let data = try await post("/api/allow-hour", on ? [:] : ["action": "revoke"])
        return try Self.decoder.decode(AllowHour.self, from: data).allowUntil
    }

    /// Actions the Mac runs without asking.
    func alwaysAllowed() async throws -> [AlwaysAllowEntry] { try await get("/api/always-allow", as: AlwaysAllowList.self).entries }

    /// Call only after the device owner confirmed (Face ID or passcode) on this iPhone.
    func addAlwaysAllow(key: String) async throws {
        try await post("/api/always-allow", ["action": "add", "key": key, "confirmed": "deviceOwner"])
    }

    func revokeAlwaysAllow(key: String) async throws {
        try await post("/api/always-allow", ["action": "revoke", "key": key])
    }

    /// The Mac's screen, at most `width` pixels wide. With the last `etag`, an unchanged screen downloads nothing.
    /// Older Macs ignore the size and always send the full picture.
    func screen(width: Int, quality: Double, etag: String?) async throws -> ScreenFrame {
        let path = "/api/screen?w=\(width)&q=\(String(format: "%.2f", quality))"
        let (data, http) = try await raw("GET", path, headers: etag.map { ["If-None-Match": $0] } ?? [:], timeout: 10)
        if http.statusCode == 304 { return .unchanged }
        return .image(data, etag: http.value(forHTTPHeaderField: "ETag"))
    }

    /// One-shot question through /ask: the Mac answers in short plain text, made for listening (used by Siri).
    func ask(_ question: String) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: ["q": question])
        return String(decoding: try await raw("POST", "/ask", body: body, timeout: 180).0, as: UTF8.self)
    }
}

/// Accepts the Mac's self-signed certificate only if its fingerprint matches the pairing code.
/// With no expected fingerprint (pairing by hand), it trusts the first certificate it sees and records it.
final class Pinning: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let expected: String?
    private let lock = NSLock()
    private var _seen: String?
    private var _rejected = false

    init(expected: String?) { self.expected = expected }

    var seen: String? { lock.withLock { _seen } }
    var rejected: Bool { lock.withLock { _rejected } }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge)
        async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else { return (.performDefaultHandling, nil) }
        guard let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else {
            return (.cancelAuthenticationChallenge, nil)
        }
        let fp = Signing.fingerprint(SecCertificateCopyData(leaf) as Data)
        lock.withLock { _seen = fp }
        if let expected, expected != fp {
            lock.withLock { _rejected = true }
            return (.cancelAuthenticationChallenge, nil)
        }
        return (.useCredential, URLCredential(trust: trust))
    }
}

/// A photo or PDF the user attached on the phone. Sent to the Mac as base64.
struct Attachment: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let data: Data
}
