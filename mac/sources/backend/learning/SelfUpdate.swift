// Self-update: Jarvis asks Claude Code (in the terminal, headless) to change its own source,
// checks it compiles, shows you the diff, and installs only when you click Install. Every update can be undone.
import AppKit
import Combine

@MainActor
final class SelfUpdate: ObservableObject {
    static let shared = SelfUpdate()

    enum Phase: Equatable {
        case idle
        case working(String)                       // what's happening now
        case ready(summary: String, stat: String, diff: String)
        case failed(String)
    }

    @Published var phase = Phase.idle
    @Published var request = ""
    @Published var started: Date?
    private var process: Process?
    private var task: Task<Void, Never>?
    private let d = UserDefaults.standard

    /// The app's source folder. Set `projectFolder` in UserDefaults to move it; defaults to ~/Projects/evanth-ai.
    static var project: URL {
        let path = UserDefaults.standard.string(forKey: "projectFolder") ?? "~/Projects/evanth-ai"
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    }
    nonisolated static var claudePath: String? {
        ["/opt/homebrew/bin/claude", "/usr/local/bin/claude", NSHomeDirectory() + "/.claude/local/claude", NSHomeDirectory() + "/.local/bin/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    var lastInstalled: (summary: String, before: String)? {
        guard let s = d.string(forKey: "selfUpdateSummary"), let b = d.string(forKey: "selfUpdateBefore") else { return nil }
        return (s, b)
    }
    private var pendingBefore: String?

    // MARK: Run

    func start(_ text: String) {
        let ask = text.trimmed
        guard !ask.isEmpty, task == nil else { return }
        guard FileManager.default.fileExists(atPath: Self.project.appendingPathComponent("mac/sources").path) else {
            phase = .failed("\(Brand.name)'s source folder isn't at \(Self.project.path).")
            return
        }
        guard let claude = Self.claudePath else {
            phase = .failed("Claude Code isn't installed. Install it, sign in once in Terminal with `claude`, then try again.")
            return
        }
        request = ask
        started = Date()
        task = Task {
            do {
                phase = .working("Saving a snapshot so this can be undone…")
                let before = try await snapshot()
                pendingBefore = before

                phase = .working("Claude Code is changing \(Brand.name)…")
                let result = try await runClaude(claude, ask)

                phase = .working("Checking that it compiles…")
                let check = await sh("/usr/bin/swiftc", ["-typecheck", "-target", "arm64-apple-macosx14.0"] + swiftFiles())
                guard check.status == 0 else {
                    _ = await git(["reset", "--hard", before])
                    throw JarvisError("The change didn't compile, so it was discarded.\n\n" + check.output.clipped(1500))
                }
                let stat = await git(["diff", "--stat", before]).output
                guard !stat.trimmed.isEmpty else { throw JarvisError("Claude Code finished without changing anything.\n\n" + result.clipped(800)) }
                let diff = await git(["diff", before]).output
                _ = await git(["add", "-A"])
                _ = await git(["commit", "-m", "\(Brand.name) self-update: \(ask.clipped(70))"])
                phase = .ready(summary: result, stat: stat, diff: diff)
                Store.shared.record("🛠", "Self-update ready: \(ask.clipped(80))")
                Mac.notify("\(Brand.name) update is ready", "Review it in Settings → Improve, then Install.")
            } catch is CancellationError {
                phase = .idle
            } catch {
                phase = .failed(error.localizedDescription)
            }
            task = nil
            process = nil
        }
    }

    func cancel() {
        process?.terminate()
        task?.cancel()
        if let before = pendingBefore { Task { _ = await git(["reset", "--hard", before]) } }
        phase = .idle
    }

    func discard() {
        guard let before = pendingBefore else { phase = .idle; return }
        Task {
            _ = await git(["reset", "--hard", before])
            Store.shared.record("↩︎", "Discarded self-update: \(request.clipped(80))")
            phase = .idle
        }
    }

    /// Builds and installs the new version, then reopens Jarvis. Runs detached because mac/build.sh quits Jarvis.
    func install() {
        guard case .ready = phase, let before = pendingBefore else { return }
        d.set(request.clipped(120), forKey: "selfUpdateSummary")
        d.set(before, forKey: "selfUpdateBefore")
        Store.shared.record("⬆️", "Installed self-update: \(request.clipped(80))")
        rebuildAndRelaunch()
    }

    /// Puts the previous version back and reinstalls it.
    func undoLast() {
        guard let last = lastInstalled else { return }
        Task {
            if await git(["revert", "--no-edit", "HEAD"]).status != 0 {
                _ = await git(["reset", "--hard", last.before])
            }
            Store.shared.record("↩︎", "Undid self-update: \(last.summary)")
            d.removeObject(forKey: "selfUpdateSummary")
            d.removeObject(forKey: "selfUpdateBefore")
            rebuildAndRelaunch()
        }
    }

    private func rebuildAndRelaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        let log = Self.project.appendingPathComponent("build/last-update.log").path
        p.arguments = ["-c", "cd \"$0\" && mkdir -p build && (./mac/build.sh > \"$1\" 2>&1; open \"$HOME/Applications/Jarvis.app\")",
                       Self.project.path, log]
        p.environment = env()
        try? p.run()
    }

    // MARK: Steps

    private func snapshot() async throws -> String {
        if await git(["rev-parse", "--is-inside-work-tree"]).status != 0 {
            _ = await git(["init", "-q"])
            let ignore = Self.project.appendingPathComponent(".gitignore")
            if !FileManager.default.fileExists(atPath: ignore.path) {
                try? "build/\n.DS_Store\n".write(to: ignore, atomically: true, encoding: .utf8)
            }
        }
        _ = await git(["add", "-A"])
        let dirty = await git(["status", "--porcelain"]).output
        let noCommitsYet = await git(["rev-parse", "HEAD"]).status != 0
        if !dirty.trimmed.isEmpty || noCommitsYet {
            let c = await git(["-c", "user.name=Jarvis", "-c", "user.email=jarvis@localhost", "commit", "-q", "--allow-empty", "-m", "Snapshot before self-update"])
            guard c.status == 0 else { throw JarvisError("Couldn't save a snapshot: " + c.output.clipped(400)) }
        }
        let head = await git(["rev-parse", "HEAD"]).output.trimmed
        guard !head.isEmpty else { throw JarvisError("Couldn't save a snapshot.") }
        return head
    }

    private func runClaude(_ claude: String, _ ask: String) async throws -> String {
        let prompt = """
        You are improving \(Brand.name), the native macOS assistant app in this folder.
        Read docs/rules.md and follow every rule, then docs/system-and-features.md,
        then the relevant files in mac/sources/ (backend/ for logic, ui/ for views).

        Change requested by \(Brand.name)'s user:
        \(ask)

        Rules:
        - Only edit files inside this folder. Keep the change focused; don't refactor unrelated code.
        - Don't change the Keychain service name, the data file names in Application Support, or the signing setup in mac/build.sh.
        - Keep \(Brand.name)'s safety behaviour: approvals for serious steps, blocked apps, never paying or deleting, honest secretary replies.
        - When done, make sure it compiles: swiftc -typecheck -target arm64-apple-macosx14.0 $(find mac/sources -name "*.swift") — fix every error.
        - Update docs/system-and-features.md if behaviour changes.
        - Finish with a short plain-English summary (3–5 lines) of what you changed, for a non-technical reader.
        """
        let tools = "Read,Edit,Write,Glob,Grep,Bash(swiftc -typecheck:*)"
        let out = await sh(claude, ["-p", prompt, "--permission-mode", "acceptEdits", "--allowedTools", tools,
                                    "--output-format", "json", "--max-budget-usd", "15"], track: true)
        try Task.checkCancellation()
        if let data = out.output.data(using: .utf8),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            if obj["subtype"] as? String == "error_max_budget_usd" {
                throw JarvisError("Claude Code reached the $15 usage cap for one update before finishing, so nothing was changed. Try a smaller, more specific change.")
            }
            if obj["is_error"] as? Bool == true {
                throw JarvisError("Claude Code stopped: " + ((obj["result"] as? String) ?? out.output).clipped(800))
            }
            return (obj["result"] as? String ?? "").trimmed
        }
        guard out.status == 0 else {
            throw JarvisError("Claude Code didn't finish. If it isn't signed in, run `claude` once in Terminal.\n\n" + out.output.clipped(800))
        }
        return out.output.trimmed
    }

    /// Every Swift file under mac/sources, in all its folders.
    private func swiftFiles() -> [String] {
        let dir = Self.project.appendingPathComponent("mac/sources")
        let all = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        return all.filter { $0.pathExtension == "swift" }.map(\.path).sorted()
    }

    private func git(_ args: [String]) async -> (status: Int32, output: String) {
        await sh("/usr/bin/git", ["-C", Self.project.path] + args)
    }

    private func env() -> [String: String] {
        var e = ProcessInfo.processInfo.environment
        e["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + NSHomeDirectory() + "/.local/bin"
        e["GIT_AUTHOR_NAME"] = e["GIT_AUTHOR_NAME"] ?? "Jarvis"
        e["GIT_AUTHOR_EMAIL"] = e["GIT_AUTHOR_EMAIL"] ?? "jarvis@localhost"
        e["GIT_COMMITTER_NAME"] = e["GIT_COMMITTER_NAME"] ?? "Jarvis"
        e["GIT_COMMITTER_EMAIL"] = e["GIT_COMMITTER_EMAIL"] ?? "jarvis@localhost"
        return e
    }

    private func sh(_ path: String, _ args: [String], track: Bool = false) async -> (status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.currentDirectoryURL = Self.project
        p.environment = env()
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        if track { process = p }
        return await Task.detached {
            do { try p.run() } catch { return (Int32(-1), error.localizedDescription) }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return (p.terminationStatus, String(decoding: data, as: UTF8.self))
        }.value
    }
}
