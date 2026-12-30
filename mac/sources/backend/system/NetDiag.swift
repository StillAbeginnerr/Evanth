// "Why is my internet slow?": a look-only network check that never stops at a raw exit code.
// It tries Apple's networkQuality first; if that is missing, fails or times out, it falls back to a small
// download speed test. It always pings the router (gateway) and a public host, checks name lookups (DNS),
// and traces the route when the public host is slow, then explains the result in plain words.
import Foundation

enum NetDiag {
    struct Ping { var loss: Double; var avgMs: Double? }

    /// Runs the whole check. Returns a plain-language verdict followed by the measurements.
    static func run() async -> String {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        var details: [String] = []

        // 1. Router and connection type.
        let route = await Shell.run("/sbin/route -n get default", in: home, timeout: 10)
        let gateway = field("gateway", in: route.output)
        let iface = field("interface", in: route.output)
        guard route.status == 0, let gw = gateway else {
            return """
            Verdict: Your Mac isn't connected to any network right now (no router found), so nothing can load.
            Next steps: turn Wi-Fi off and on from the menu bar, or check the cable; then try again.
            """
        }
        let kind = iface.map(connectionKind) ?? ""
        details.append("Router (gateway): \(gw) via \(iface ?? "unknown") \(kind)")

        // 2. Speed: networkQuality first, then a plain download test.
        var downMbps: Double?
        var upMbps: Double?
        var rpm: Double?
        let nq = await Shell.run("/usr/bin/networkQuality -c", in: home, timeout: 45)
        if nq.status == 0, let json = jsonObject(in: nq.output) {
            downMbps = (json["dl_throughput"] as? Double).map { $0 / 1_000_000 }
            upMbps = (json["ul_throughput"] as? Double).map { $0 / 1_000_000 }
            rpm = json["responsiveness"] as? Double
        }
        if downMbps == nil {
            let reason = nq.status == 15 ? "it timed out" : nq.status == -1 ? "it isn't available" : "it stopped with exit code \(nq.status)"
            details.append("Apple's speed test (networkQuality) didn't finish: \(reason). Used a download test instead.")
            let dl = await Shell.run(
                "/usr/bin/curl -s -o /dev/null --max-time 15 -w '%{speed_download}' 'https://speed.cloudflare.com/__down?bytes=25000000'",
                in: home, timeout: 20)
            if let bytesPerSec = Double(dl.output.trimmed), bytesPerSec > 0 {
                downMbps = bytesPerSec * 8 / 1_000_000
            } else {
                details.append("The download test couldn't finish either (exit code \(dl.status)).")
            }
        }
        if let d = downMbps { details.append(String(format: "Download: %.1f Mbps", d)) }
        if let u = upMbps { details.append(String(format: "Upload: %.1f Mbps", u)) }
        if let r = rpm { details.append(String(format: "Responsiveness: %.0f round-trips per minute", r)) }

        // 3. Ping the router and a public host.
        let gwPing = parsePing(await Shell.run("/sbin/ping -c 5 -i 0.3 -t 6 \(gw)", in: home, timeout: 10).output)
        let pubPing = parsePing(await Shell.run("/sbin/ping -c 5 -i 0.3 -t 6 1.1.1.1", in: home, timeout: 10).output)
        details.append("Router ping: \(describe(gwPing))")
        details.append("Internet ping (1.1.1.1): \(describe(pubPing))")

        // 4. Name lookups (DNS).
        let dig = await Shell.run("/usr/bin/dig +time=3 +tries=1 apple.com", in: home, timeout: 8)
        let dnsMs = firstNumber(after: "Query time:", in: dig.output)
        details.append(dnsMs.map { String(format: "Name lookup (DNS): %.0f ms", $0) } ?? "Name lookup (DNS): failed")

        // 5. Trace the route only when the internet side looks bad.
        let routerOK = gwPing.loss < 10 && (gwPing.avgMs ?? 999) < 30
        let publicOK = pubPing.loss < 10 && (pubPing.avgMs ?? 999) < 120
        var slowHop: String?
        if !publicOK {
            let tr = await Shell.run("/usr/sbin/traceroute -n -w 1 -q 1 -m 12 1.1.1.1", in: home, timeout: 30)
            slowHop = firstSlowHop(tr.output)
            details.append("Route to the internet:\n" + tr.output.trimmed.split(separator: "\n").prefix(13).joined(separator: "\n"))
        }

        // 6. Plain-language verdict.
        var verdict: String
        var next: String
        if gwPing.avgMs == nil {
            verdict = "Your Mac can't reach your router, so the problem is the Wi-Fi or cable between them."
            next = "Turn Wi-Fi off and on, move closer to the router, or restart the router."
        } else if !routerOK {
            verdict = "The link between your Mac and your router is weak (slow or dropping replies). That's most likely why things feel slow."
            next = kind == "(Wi-Fi)"
                ? "Move closer to the router, or restart Wi-Fi. A cable or the 5 GHz network helps if you have it."
                : "Check the cable and restart the router."
        } else if pubPing.avgMs == nil {
            verdict = "Your router is fine, but nothing gets through to the internet. The problem is your router's connection or your internet provider."
            next = "Restart the router (unplug it for 30 seconds). If it's still down, call your internet provider."
        } else if !publicOK {
            verdict = "Your Wi-Fi and router are fine; the slowdown is past your router, at your internet provider" + (slowHop.map { " (delays start around \($0))" } ?? "") + "."
            next = "Restart the router. If it stays slow, it's likely your provider; a call to them can help."
        } else if let d = downMbps, d < 5 {
            verdict = String(format: "Your connection is working but slow: about %.1f Mbps download. Video and big pages will struggle.", d)
            next = "Pause big downloads, cloud backups or streams on other devices, then restart the router if needed."
        } else if let ms = dnsMs, ms > 300 {
            verdict = String(format: "Your connection is fine, but looking up website names is slow (%.0f ms), so pages take a while to start loading.", ms)
            next = "Restart the router. If it keeps happening, a different DNS server (like 1.1.1.1) in Wi-Fi settings can help."
        } else if dnsMs == nil {
            verdict = "Your connection reaches the internet, but website name lookups (DNS) are failing, so pages may not open."
            next = "Restart the router, or set a DNS server such as 1.1.1.1 in System Settings → Network."
        } else {
            let speed = downMbps.map { String(format: " (about %.0f Mbps download)", $0) } ?? ""
            verdict = "Your internet looks healthy right now\(speed). The slowness is probably the website itself or the browser."
            next = "Try another site, close extra tabs, or restart the browser. If it was slow a moment ago, it may have been a short blip."
        }
        return "Verdict: \(verdict)\nNext steps: \(next)\n\nMeasurements:\n- " + details.joined(separator: "\n- ")
    }

    // MARK: - Parsing helpers

    private static func field(_ name: String, in text: String) -> String? {
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, parts[0] == name, !parts[1].isEmpty { return parts[1] }
        }
        return nil
    }

    private static func connectionKind(_ iface: String) -> String {
        let out = Process.output("/usr/sbin/networksetup", ["-listallhardwareports"])
        let blocks = out.components(separatedBy: "\n\n")
        guard let b = blocks.first(where: { $0.contains("Device: \(iface)\n") || $0.hasSuffix("Device: \(iface)") }) else { return "" }
        return b.contains("Wi-Fi") ? "(Wi-Fi)" : b.contains("Ethernet") || b.contains("LAN") ? "(cable)" : ""
    }

    private static func jsonObject(in text: String) -> [String: Any]? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") else { return nil }
        let data = Data(text[start...end].utf8)
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func parsePing(_ text: String) -> Ping {
        var loss = 100.0
        if let r = text.range(of: #"([\d.]+)% packet loss"#, options: .regularExpression) {
            loss = Double(text[r].split(separator: "%").first ?? "") ?? 100
        }
        // "round-trip min/avg/max/stddev = 1.2/3.4/5.6/0.7 ms"
        var avg: Double?
        if let r = text.range(of: #"= [\d.]+/[\d.]+/"#, options: .regularExpression) {
            let nums = text[r].dropFirst(2).split(separator: "/")
            if nums.count >= 2 { avg = Double(nums[1]) }
        }
        return Ping(loss: loss, avgMs: avg)
    }

    private static func describe(_ p: Ping) -> String {
        guard let a = p.avgMs else { return "no reply" }
        return String(format: "%.0f ms average, %.0f%% lost", a, p.loss)
    }

    private static func firstNumber(after label: String, in text: String) -> Double? {
        guard let r = text.range(of: label) else { return nil }
        let rest = text[r.upperBound...].trimmingCharacters(in: .whitespaces)
        return Double(rest.prefix(while: { $0.isNumber || $0 == "." }))
    }

    /// The first hop beyond the router whose time is above 100 ms.
    private static func firstSlowHop(_ text: String) -> String? {
        for line in text.split(separator: "\n").dropFirst(2) {   // skip header and the router itself
            let cols = line.split(separator: " ")
            guard cols.count >= 2, Int(cols[0]) != nil else { continue }
            // "*" only means a hop ignores pings, so it doesn't count as slow.
            if let msIdx = cols.firstIndex(of: "ms"), msIdx > 0, let ms = Double(cols[msIdx - 1]), ms > 100 {
                return "hop \(cols[0]) (\(cols[1]))"
            }
        }
        return nil
    }
}

private extension Process {
    static func output(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
