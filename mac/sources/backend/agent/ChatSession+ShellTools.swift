// Tools that run things on the Mac: shell commands (sudo only with the saved password), the internet check, Claude Code.
import AppKit

@MainActor
extension ChatSession {
    /// Shell commands, the internet check, and Claude Code research or changes in a folder.
    func runShellTool(_ call: ToolCall) async throws -> [String: Any]? {
        let arg = call.arg, ok = call.ok, fail = call.fail, denied = ToolCall.denied
        switch call.name {
        case "run_command":
            return await runCommand(call)
        case "check_internet":
            add(.activity, "📶 Checking your internet: speed, router, and the route out… up to a minute")
            let report = await NetDiag.run()
            let verdict = report.split(separator: "\n").first.map(String.init) ?? report
            store.record("📶", "Checked the internet · \(verdict.clipped(100))")
            store.logEvent("command_run", "check_internet → \(verdict.clipped(120))", app: "Terminal")
            if let i = items.lastIndex(where: { $0.role == .activity && $0.text.hasPrefix("📶 Checking") }) {
                items[i].text = "✓ Checked your internet"; tick += 1
            } else { add(.activity, "✓ Checked your internet") }
            return ok(report)
        case "ask_claude_code":
            let path = (arg("folder") as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
                return fail("There's no folder at \(arg("folder")).")
            }
            guard path.hasPrefix(NSHomeDirectory()) else { return fail("Only folders inside the user's home folder are allowed.") }
            let short = path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
            add(.activity, "🧑‍💻 Claude Code is reading \(short)… this can take a few minutes")
            let task = arg("task") + "\n\nYou are read-only: don't try to edit files. Answer concisely for a busy founder, with file paths (and line numbers where useful)."
            let r = await ClaudeCodeCLI.run(prompt: task, in: URL(fileURLWithPath: path),
                                            allowedTools: "Read,Glob,Grep,Bash(git log:*),Bash(git diff:*),Bash(git status:*),Bash(git show:*),Bash(ls:*)",
                                            budget: 5)
            store.record("🧑‍💻", "Claude Code researched \(short): \(arg("task").clipped(80))")
            if !r.ok, let note = pauseForLimit(r.text) { return fail(note) }
            add(.activity, r.ok ? "✓ Claude Code answered" : "Claude Code didn't finish")
            return r.ok ? ok(r.text) : fail(r.text)
        case "change_code_with_claude":
            let path = (arg("folder") as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
                return fail("There's no folder at \(arg("folder")).")
            }
            guard path.hasPrefix(NSHomeDirectory()) else { return fail("Only folders inside the user's home folder are allowed.") }
            let short = path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
            guard await approve("Let Claude Code change files in \(short): \(arg("task").clipped(120))", risky: true,
                                key: AlwaysAllow.key("change_code_with_claude", short)) else { return fail(denied) }
            add(.activity, "🧑‍💻 Claude Code is changing files in \(short)… this can take a few minutes")
            let task = arg("task") + "\n\nMake the change in the files directly. Keep edits to what was asked. Reply with a short list of the files changed and whether the build or tests passed."
            let r = await ClaudeCodeCLI.run(prompt: task, in: URL(fileURLWithPath: path),
                                            allowedTools: "Read,Glob,Grep,Edit,Write,Bash(git status:*),Bash(git diff:*),Bash(git log:*),Bash(ls:*)",
                                            budget: 10, write: true)
            store.record("🧑‍💻", "Claude Code changed \(short): \(arg("task").clipped(80))")
            if !r.ok, let note = pauseForLimit(r.text) { return fail(note) }
            add(.activity, r.ok ? "✓ Claude Code finished the changes" : "Claude Code didn't finish")
            return r.ok ? ok(r.text) : fail(r.text)
        default:
            return nil
        }
    }

    /// run_command: classify the command, ask when it changes something, run it, report the result.
    private func runCommand(_ call: ToolCall) async -> [String: Any] {
        let arg = call.arg, ok = call.ok, fail = call.fail, input = call.input, denied = ToolCall.denied
        let command = (input["command"] as? String ?? "").trimmed
        guard !command.isEmpty else { return fail("command is empty") }
        let folderArg = arg("folder").isEmpty ? "~" : arg("folder")
        let path = (folderArg as NSString).expandingTildeInPath
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
            return fail("There's no folder at \(folderArg).")
        }
        let short = path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        let kind = Shell.classify(command)
        if kind == .needsPassword { return await runAsAdmin(call, command: command, path: path, short: short) }
        if routine != nil && kind != .lookOnly {
            needsAttention = true
            return fail("Routines can only run look-only commands. Notify the user to run this instead: \(command)")
        }
        let why = arg("why")
        let desc = "Run `\(command)` in \(short)" + (why.isEmpty ? "" : " · \(why)")
        guard await approve(desc, risky: kind != .lookOnly, protectedOverride: kind == .destructive,
                            key: AlwaysAllow.key("run_command", command, short)) else { return fail(denied) }
        add(.activity, "⌨︎ Running `\(command.clipped(80))` in \(short)…")
        let r = await Shell.run(command, in: URL(fileURLWithPath: path))
        store.record("⌨︎", "Ran `\(command.clipped(100))` in \(short) · exit \(r.status)")
        store.logEvent("command_run", "\(command.clipped(120)) → exit \(r.status)", app: "Terminal")
        let doneText = r.status == 0 ? "✓ Ran `\(command.clipped(60))`" : Self.commandEndLine(r.status, command)
        if let i = items.lastIndex(where: { $0.role == .activity && $0.text.hasPrefix("⌨︎ Running") }) {
            items[i].text = doneText; tick += 1
        } else { add(.activity, doneText) }
        if r.status == -2 || r.status == -3 { return fail(Self.stoppedNote + r.output) }
        let netWords = ["networkquality", "ping ", "traceroute", "speedtest", "route -n"]
        let netHint = r.status != 0 && netWords.contains(where: { command.lowercased().contains($0) })
            ? "\nThis was a network check. Don't report the exit code alone: call check_internet for a full diagnosis with fallbacks." : ""
        return r.status == 0 ? ok("Exit code 0.\n\(r.output)") : fail("Exit code \(r.status).\n\(r.output)\(netHint)")
    }

    /// A `sudo` command: never in routines or from the iPhone, needs the saved Mac password, always asks first.
    private func runAsAdmin(_ call: ToolCall, command: String, path: String, short: String) async -> [String: Any] {
        let arg = call.arg, ok = call.ok, fail = call.fail, denied = ToolCall.denied
        guard routine == nil && !remote else {
            return fail("sudo isn't used for routines or iPhone requests. Ask the user to run it at the Mac: \(command)")
        }
        guard Vault.hasPassword else {
            return fail("sudo needs the user's Mac password, and none is saved. Tell them they can save it in Settings → \(Brand.name) mode → Mac password, or run this in Terminal: \(command)")
        }
        let inner = Shell.classify(command.replacingOccurrences(of: "sudo ", with: ""))
        let why = arg("why")
        let desc = "Run as administrator `\(command)` in \(short)" + (why.isEmpty ? "" : " · \(why)")
        guard await approve(desc, risky: true, protectedOverride: inner == .destructive) else { return fail(denied) }
        if !Vault.unlocked {
            add(.activity, "🔐 Touch ID to use your Mac password for the next hour")
            guard await Vault.unlock(reason: "use your Mac password for the next hour") else {
                return fail("The user didn't unlock the saved password. Stop and ask what they'd like to do.")
            }
            store.record("🔐", "Unlocked the saved Mac password for 1 hour")
        }
        add(.activity, "⌨︎ Running as administrator `\(command.clipped(80))`…")
        let r = await Vault.runSudo(command, in: URL(fileURLWithPath: path))
        store.record("🔐", "Ran as administrator `\(command.clipped(100))` in \(short) · exit \(r.status)")
        store.logEvent("command_run", "sudo \(command.clipped(120)) → exit \(r.status)", app: "Terminal")
        add(.activity, r.status == 0 ? "✓ Finished `\(command.clipped(60))`" : Self.commandEndLine(r.status, command))
        if r.status == -2 || r.status == -3 { return fail(Self.stoppedNote + r.output) }
        return r.status == 0 ? ok("Exit code 0.\n\(r.output)") : fail("Exit code \(r.status).\n\(r.output)")
    }
}
