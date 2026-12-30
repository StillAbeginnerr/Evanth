// Ask Jarvis from your iPhone: a Shortcut saves your request into iCloud Drive/Jarvis/Requests,
// Jarvis answers into iCloud Drive/Jarvis/Replies under the same name. No server; secured by your Apple ID.
import AppKit
import Combine

@MainActor
final class PhoneRelay: ObservableObject {
    static let shared = PhoneRelay()
    static let routineID = UUID(uuidString: "00000000-0000-0000-0000-00000000A11E")!

    @Published var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: "phoneRelayOn")
            if enabled { setUpFolders() }
        }
    }
    @Published var working = false
    @Published var lastRequest: Date?

    private var timer: Timer?
    private var session: ChatSession?
    private var sessionUsed = Date.distantPast

    static let iCloud = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
    static let root = iCloud.appendingPathComponent("\(Brand.name)")
    static let requests = root.appendingPathComponent("Requests")
    static let replies = root.appendingPathComponent("Replies")
    static var iCloudAvailable: Bool { FileManager.default.fileExists(atPath: iCloud.path) }

    init() {
        enabled = UserDefaults.standard.object(forKey: "phoneRelayOn") as? Bool ?? false
    }

    func start() {
        if enabled { setUpFolders() }
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
            MainActor.assumeIsolated { PhoneRelay.shared.tick() }
        }
    }

    private func setUpFolders() {
        guard Self.iCloudAvailable else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.requests, withIntermediateDirectories: true)
        try? fm.createDirectory(at: Self.replies, withIntermediateDirectories: true)
        let readme = Self.root.appendingPathComponent("README.txt")
        if !fm.fileExists(atPath: readme.path) {
            try? """
            \(Brand.name) reads requests saved in Requests/ (plain .txt files) and writes its answer to Replies/ with the same file name.
            Your "Ask \(Brand.name)" Shortcut on iPhone does this for you. Don't share this folder with anyone: whoever can write here can ask \(Brand.name) to do things on your Mac.
            """.write(to: readme, atomically: true, encoding: .utf8)
        }
    }

    private func tick() {
        guard enabled, !working, Self.iCloudAvailable else { return }
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: Self.requests, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for url in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = url.lastPathComponent
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                // Not downloaded to this Mac yet: ask iCloud for it and check again shortly.
                let real = url.deletingLastPathComponent().appendingPathComponent(String(name.dropFirst().dropLast(".icloud".count)))
                try? fm.startDownloadingUbiquitousItem(at: real)
                continue
            }
            guard name.lowercased().hasSuffix(".txt") || !name.contains(".") else { continue }
            handle(url)
            return
        }
    }

    private func handle(_ url: URL) {
        let text = ((try? String(contentsOf: url, encoding: .utf8)) ?? "").trimmed
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
        try? FileManager.default.removeItem(at: url)
        // One fixed reply file keeps the iPhone Shortcut simple. Clear the old one first.
        let replyURL = Self.replies.appendingPathComponent("reply.txt")
        try? FileManager.default.removeItem(at: replyURL)
        guard !text.isEmpty else { return }
        // A common Shortcut slip: saving the file-name Text instead of the renamed message.
        if text.lowercased().hasPrefix("ask-") && text.lowercased().hasSuffix(".txt") && !text.contains(" ") {
            write("Your Shortcut sent its file name instead of your message. In Set Name, rename Provided Input (not Text), and in Save File, save Renamed Item.", to: replyURL)
            return
        }
        guard Date().timeIntervalSince(modified) < 15 * 60 else {
            write("That request is more than 15 minutes old, so I skipped it. Please ask again.", to: replyURL)
            return
        }
        Task {
            let reply = await answer(text)
            write(reply, to: replyURL)
        }
    }

    /// Answers one phone request (used by both the iCloud relay and the direct Wi-Fi connection).
    func answer(_ text: String) async -> String {
        guard !working else { return "\(Brand.name) is busy with another request from your phone. Try again in a moment." }
        working = true
        lastRequest = Date()
        defer { working = false }
        return await run(String(text.prefix(4000)))
    }

    private func run(_ text: String) async -> String {
        let fresh = ["new", "new chat", "start over"].contains(text.lowercased())
        if session == nil || fresh || Date().timeIntervalSince(sessionUsed) > 30 * 60 {
            session = ChatSession(routine: Routine(id: Self.routineID, name: "iPhone", instruction: "", usesApps: true, secretary: false))
            let front = NSWorkspace.shared.frontmostApplication
            session?.setContext(CapturedContext(app: front, appName: front?.localizedName ?? "No app"))
            if fresh { return "OK, starting a new conversation." }
        }
        sessionUsed = Date()
        guard let session else { return "\(Brand.name) couldn't start." }
        Store.shared.record("📱", "iPhone asked: \(text.clipped(90))")
        Mac.notify("📱 Request from your iPhone", text.clipped(140))
        session.clearAttention()
        let (answer, _) = await session.runHeadless(text)
        var reply = answer.isEmpty ? "Done." : answer
        if session.needsAttention {
            reply += "\n\nSome steps need your approval, so I held them. Open \(Brand.name) on your Mac to finish."
            Mac.notify("📱 iPhone request needs you", "Open \(Brand.name) to approve: \(text.clipped(100))")
        }
        for mark in ["**", "__", "`", "### ", "## ", "# "] { reply = reply.replacingOccurrences(of: mark, with: "") }
        return reply
    }

    private func write(_ text: String, to url: URL) {
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }
}
