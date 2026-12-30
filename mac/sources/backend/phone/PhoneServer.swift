// The control connection the Jarvis iPhone app talks to: listens on the local network (plain and TLS),
// checks the access code or request signature, and hands each request to the API.
import AppKit
import CryptoKit
import Network
import Combine

@MainActor
final class PhoneServer: ObservableObject {
    static let shared = PhoneServer()
    static let port: UInt16 = 51789
    /// The encrypted port the Jarvis iPhone app uses. The plain port stays for the Siri Shortcut and older app builds.
    static let tlsPort: UInt16 = 51790

    @Published var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "phoneServerOn")
            enabled ? listen() : stop()
        }
    }
    @Published var token: String
    @Published var status = "Off"
    private var listener: NWListener?
    private var tlsListener: NWListener?
    /// SHA-256 of the TLS certificate, put in the pairing code so the iPhone can pin it.
    @Published private(set) var tlsFingerprint: String?
    private var seenNonces: [String: Date] = [:]
    /// Small grayscale thumbnails of the last screen frames sent, by ETag, to tell real changes from pixel noise.
    private var screenFrames: [(etag: String, pixels: [UInt8])] = []
    var remoteSessions: [String: ChatSession] = [:]
    /// Recent completions (background tasks, routines, iPhone chats), for the iPhone app's notifications.
    private(set) var events: [[String: Any]] = []

    /// Called where the Mac already announces a finish (it also shows its own notification there).
    func recordCompletion(kind: String, title: String, status: String, summary: String) {
        let seq = max(Int(Date().timeIntervalSince1970 * 1000), ((events.last?["seq"] as? Int) ?? 0) + 1)
        events.append(["seq": seq, "kind": kind, "title": title.replacingOccurrences(of: "\n", with: " ").clipped(80),
                       "status": status, "summary": summary.replacingOccurrences(of: "\n", with: " ").clipped(200),
                       "finished": ISO8601DateFormatter().string(from: Date())])
        if events.count > 50 { events.removeFirst(events.count - 50) }
    }

    init() {
        enabled = UserDefaults.standard.object(forKey: "phoneServerOn") as? Bool ?? false
        token = UserDefaults.standard.string(forKey: "phoneServerToken") ?? PhoneServer.newToken()
        UserDefaults.standard.set(token, forKey: "phoneServerToken")
    }

    static func newToken() -> String {
        let chars = Array("abcdefghijkmnpqrstuvwxyz23456789")
        return String((0..<20).map { _ in chars.randomElement()! })
    }

    func regenerateToken() {
        token = Self.newToken()
        UserDefaults.standard.set(token, forKey: "phoneServerToken")
    }

    static var hostName: String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/scutil")
        p.arguments = ["--get", "LocalHostName"]
        let pipe = Pipe()
        p.standardOutput = pipe
        try? p.run()
        p.waitUntilExit()
        let name = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmed
        return name.isEmpty ? "localhost" : name + ".local"
    }

    var url: String { "http://\(Self.hostName):\(Self.port)/ask" }
    /// What the iPhone app scans to pair: the Mac's address and the access code.
    var pairingLink: String {
        var link = "jarvis://pair?host=\(Self.hostName)&port=\(Self.port)&token=\(token)"
        if let fp = tlsFingerprint { link += "&tls=\(Self.tlsPort)&fp=\(fp)" }
        return link
    }

    func start() { if enabled { listen() } }

    private func stop() {
        listener?.cancel()
        listener = nil
        tlsListener?.cancel()
        tlsListener = nil
        status = "Off"
    }

    private func listen() {
        guard listener == nil, let port = NWEndpoint.Port(rawValue: Self.port) else { return }
        do {
            let l = try NWListener(using: .tcp, on: port)
            l.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    switch state {
                    case .ready: self?.status = "Listening on your Wi-Fi"
                    case .failed(let e): self?.status = "Couldn't start: \(e.localizedDescription)"; self?.listener = nil
                    default: break
                    }
                }
            }
            l.newConnectionHandler = { conn in
                Task { @MainActor in PhoneServer.shared.accept(conn) }
            }
            l.start(queue: .main)
            listener = l
        } catch {
            status = "Couldn't start: \(error.localizedDescription)"
        }
        listenTLS()
    }

    /// The encrypted listener. If the certificate can't be made, the app falls back to the plain port.
    private func listenTLS() {
        guard tlsListener == nil, let port = NWEndpoint.Port(rawValue: Self.tlsPort),
              let (identity, fingerprint) = PhoneTLS.identity(), let secIdentity = sec_identity_create(identity) else { return }
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secIdentity)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        guard let l = try? NWListener(using: NWParameters(tls: tls, tcp: NWProtocolTCP.Options()), on: port) else { return }
        l.newConnectionHandler = { conn in
            Task { @MainActor in PhoneServer.shared.accept(conn) }
        }
        l.start(queue: .main)
        tlsListener = l
        tlsFingerprint = fingerprint
    }

    /// A request signed with the access code: HMAC-SHA256 of method, path, time, nonce and body hash.
    /// The code itself never travels, and each signature works once, within 5 minutes.
    private func signatureValid(_ method: String, _ target: String, _ headers: [String: String], _ body: Data) -> Bool {
        guard let ts = headers["x-jarvis-time"], let t = TimeInterval(ts), abs(Date().timeIntervalSince1970 - t) < 300,
              let nonce = headers["x-jarvis-nonce"], (8...64).contains(nonce.count),
              let sig = headers["x-jarvis-signature"]?.lowercased() else { return false }
        let expected = PhoneSigning.signature(token: token, method: method, target: target, time: ts, nonce: nonce, body: body)
        guard expected.count == sig.count, zip(expected, sig).reduce(true, { $0 && $1.0 == $1.1 }) else { return false }
        let now = Date()
        seenNonces = seenNonces.filter { now.timeIntervalSince($0.value) < 600 }
        guard seenNonces[nonce] == nil else { return false }
        seenNonces[nonce] = now
        return true
    }

    /// Only private networks: home Wi-Fi, Tailscale (100.64.0.0/10) and this Mac.
    private func isPrivate(_ endpoint: NWEndpoint) -> Bool {
        guard case .hostPort(let host, _) = endpoint else { return false }
        var h = "\(host)".lowercased()
        if let pct = h.firstIndex(of: "%") { h = String(h[..<pct]) }   // drop interface scope, e.g. %en0
        if h.hasPrefix("::ffff:") { h = String(h.dropFirst(7)) }         // IPv4 address carried over IPv6
        if h.hasPrefix("10.") || h.hasPrefix("192.168.") || h.hasPrefix("127.") || h == "::1" || h.hasPrefix("fe80") || h.hasPrefix("fd") { return true }
        if h.hasPrefix("172."), let second = Int(h.split(separator: ".")[1]), (16...31).contains(second) { return true }
        if h.hasPrefix("100."), let second = Int(h.split(separator: ".")[1]), (64...127).contains(second) { return true }
        // Same home network over IPv6: the first four groups match one of this Mac's own addresses.
        if h.contains(":") { return Self.localIPv6Prefixes().contains(Self.prefix64(h)) }
        return false
    }

    private static func prefix64(_ address: String) -> String {
        address.split(separator: ":", omittingEmptySubsequences: false).prefix(4).joined(separator: ":")
    }

    private static func localIPv6Prefixes() -> Set<String> {
        var result = Set<String>()
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return result }
        defer { freeifaddrs(ifaddr) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = p {
            if let sa = cur.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET6) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    var a = String(cString: host).lowercased()
                    if let pct = a.firstIndex(of: "%") { a = String(a[..<pct]) }
                    if !a.hasPrefix("fe80"), a != "::1" { result.insert(prefix64(a)) }
                }
            }
            p = cur.pointee.ifa_next
        }
        return result
    }

    private func accept(_ conn: NWConnection) {
        conn.start(queue: .main)
        guard isPrivate(conn.endpoint) else { conn.forceCancel(); return }
        read(conn, buffer: Data())
    }

    private func read(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 1_048_576) { data, _, done, error in
            Task { @MainActor in
                var buf = buffer
                if let data { buf.append(data) }
                if error != nil { conn.cancel(); return }
                // The headers must fit in 64 KB; the body can be larger (photos and PDFs from the iPhone app).
                guard let headerEnd = buf.range(of: Data("\r\n\r\n".utf8)) else {
                    if done || buf.count > 64_000 { conn.cancel() } else { self.read(conn, buffer: buf) }
                    return
                }
                let head = String(decoding: buf[..<headerEnd.lowerBound], as: UTF8.self)
                let lines = head.components(separatedBy: "\r\n")
                var headers: [String: String] = [:]
                for line in lines.dropFirst() {
                    if let i = line.firstIndex(of: ":") {
                        headers[line[..<i].lowercased().trimmed] = String(line[line.index(after: i)...]).trimmed
                    }
                }
                let length = Int(headers["content-length"] ?? "0") ?? 0
                if length > 48_000_000 {
                    return self.sendJSON(conn, "413 Payload Too Large", ["error": "That's too large to send to the Mac (48 MB at most)."])
                }
                let body = buf[headerEnd.upperBound...]
                if body.count < length && !done { self.read(conn, buffer: buf); return }
                await self.respond(conn, requestLine: lines.first ?? "", headers: headers, body: Data(body.prefix(length)))
            }
        }
    }

    private func respond(_ conn: NWConnection, requestLine: String, headers: [String: String], body: Data) async {
        func send(_ code: String, _ text: String) {
            let bytes = Data(text.utf8)
            let head = "HTTP/1.1 \(code)\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n"
            conn.send(content: Data(head.utf8) + bytes, completion: .contentProcessed { _ in conn.cancel() })
        }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return send("400 Bad Request", "Bad request") }
        let tokenOK: Bool = {
            guard let given = headers["x-jarvis-token"], given.count == token.count else { return false }
            return zip(given, token).reduce(true, { $0 && $1.0 == $1.1 })
        }()
        guard tokenOK || signatureValid(String(parts[0]), String(parts[1]), headers, body) else {
            return send("401 Unauthorized", "Wrong access code. Copy it again from \(Brand.name) → Settings → iPhone.")
        }
        let path = String(parts[1].split(separator: "?").first ?? "")
        if path.hasPrefix("/api/") {
            let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
            if path == "/api/screen" {
                let query = URLComponents(string: String(parts[1]))?.queryItems ?? []
                let width = query.first { $0.name == "w" }.flatMap { Int($0.value ?? "") }
                let quality = query.first { $0.name == "q" }.flatMap { Double($0.value ?? "") }
                guard var jpeg = await screenJPEG() else {
                    return sendJSON(conn, "503 Service Unavailable", ["error": "\(Brand.name) needs Screen Recording permission on the Mac."])
                }
                if width != nil || quality != nil, let small = Self.scaledJPEG(jpeg, maxWidth: width ?? 1568, quality: quality ?? 0.6) {
                    jpeg = small
                }
                // "Not modified" when the screen only differs by noise (translucent blur, faint animation):
                // compare a small grayscale thumbnail with the one sent under the phone's last ETag.
                let pixels = Self.thumbnailPixels(jpeg)
                if let prev = headers["if-none-match"], let pixels,
                   let old = screenFrames.first(where: { $0.etag == prev })?.pixels, !Self.screenChanged(old, pixels) {
                    let head = "HTTP/1.1 304 Not Modified\r\nETag: \(prev)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                    conn.send(content: Data(head.utf8), completion: .contentProcessed { _ in conn.cancel() })
                    return
                }
                let etag = "\"" + SHA256.hash(data: jpeg).prefix(12).map { String(format: "%02x", $0) }.joined() + "\""
                if let pixels {
                    screenFrames.append((etag, pixels))
                    if screenFrames.count > 8 { screenFrames.removeFirst() }
                }
                let head = "HTTP/1.1 200 OK\r\nContent-Type: image/jpeg\r\nContent-Length: \(jpeg.count)\r\nETag: \(etag)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
                conn.send(content: Data(head.utf8) + jpeg, completion: .contentProcessed { _ in conn.cancel() })
                return
            }
            let (code, value) = await api(String(parts[0]), path, json, signed: !tokenOK)
            return sendJSON(conn, code, value)
        }
        guard parts[0] == "POST", path.hasPrefix("/ask") else { return send("404 Not Found", "Not found") }
        var text = String(decoding: body, as: UTF8.self).trimmed
        let type = headers["content-type"]?.lowercased() ?? ""
        if type.contains("json"), let obj = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] {
            text = ((obj["q"] ?? obj["text"] ?? obj["request"]) as? String ?? "").trimmed
        } else if type.contains("x-www-form-urlencoded") {
            text = text.components(separatedBy: "&").first { $0.hasPrefix("q=") }
                .map { String($0.dropFirst(2)).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? "" } ?? text
        }
        guard !text.isEmpty else { return send("400 Bad Request", "Empty request.") }
        let reply = await PhoneRelay.shared.answer(text)
        send("200 OK", reply)
    }
}
