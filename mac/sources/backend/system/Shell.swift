// Running shell commands on the user's Mac for Jarvis: look-only commands run straight away,
// anything that changes the Mac asks first, destructive ones always ask, and sudo uses the saved Mac password (Vault).
import Foundation

enum Shell {
    final class Handle: @unchecked Sendable { var process: Process? }
    private final class Flag: @unchecked Sendable {
        private let lock = NSLock(); private var value = false
        func set() { lock.lock(); value = true; lock.unlock() }
        var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    }

    enum Kind { case lookOnly, changes, destructive, needsPassword }

    private static let lookOnlyCommands: Set<String> = [
        "ls", "pwd", "cat", "head", "tail", "wc", "which", "whereis", "type", "echo", "date", "whoami", "uname",
        "sw_vers", "df", "du", "ps", "top", "lsof", "grep", "rg", "file", "stat", "tree", "env", "printenv",
        "system_profiler", "mdfind", "uptime", "vm_stat", "sysctl", "pmset", "networksetup", "scutil", "ifconfig",
        "ping", "dig", "nslookup", "host", "node", "bun", "python3", "swift", "xcode-select", "claude",
    ]
    private static let lookOnlyGit: Set<String> = ["status", "log", "diff", "show", "branch", "remote", "rev-parse", "blame", "shortlog", "describe", "tag"]
    private static let lookOnlyBrew: Set<String> = ["list", "info", "search", "outdated", "doctor", "--version", "config", "deps", "leaves", "services"]
    private static let destructiveMarks = [
        "rm ", "rm\t", "rmdir", "git push", "reset --hard", "git clean", "checkout --", "--force", "push -f", "mkfs", "diskutil",
        "dd if=", "chmod -r", "chown -r", "killall", "kill ", "pkill", "uninstall", "launchctl", "defaults delete",
        "-delete", "| sh", "|sh", "| bash", "|bash", "| zsh", "truncate", "shred", "trash", "> /", "drop table", "drop database",
    ]

    /// True when a command runs git (or gh) with anything other than a read-only subcommand.
    /// Handles `git -C path push`, extra spaces, and chained commands.
    static func gitActionNeedsApproval(_ command: String) -> Bool {
        let tokens = command.lowercased().split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == ";" || $0 == "&" || $0 == "|" || $0 == "(" || $0 == ")" }).map(String.init)
        for (i, t) in tokens.enumerated() where t == "gh" || t == "git" {
            if t == "gh" { return true }                       // gh can push, release or merge: always ask
            var j = i + 1
            while j < tokens.count {
                if tokens[j] == "-c" || tokens[j] == "-C" { j += 2; continue }
                if tokens[j].hasPrefix("-") { j += 1; continue }
                break
            }
            guard j < tokens.count else { return true }
            if !lookOnlyGit.contains(tokens[j]) { return true }
        }
        return false
    }

    static func classify(_ command: String) -> Kind {
        let c = " " + command.lowercased().trimmed + " "
        if c.contains(" sudo ") || c.hasPrefix(" sudo") { return .needsPassword }
        if destructiveMarks.contains(where: { c.contains($0) }) { return .destructive }
        // Git guardrail: any git or gh action that isn't read-only needs the user's approval every time.
        if gitActionNeedsApproval(command) { return .destructive }
        // Anything chained, piped, redirected or substituted is treated as a change.
        if [";", "&&", "||", "|", ">", "<", "`", "$("].contains(where: { command.contains($0) }) { return .changes }
        let words = command.trimmed.split(separator: " ").map(String.init)
        guard let first = words.first else { return .changes }
        let second = words.count > 1 ? words[1] : ""
        switch first {
        case "git": return lookOnlyGit.contains(second) ? .lookOnly : .changes
        case "brew": return lookOnlyBrew.contains(second) && !(second == "services" && words.count > 2 && words[2] != "list") ? .lookOnly : .changes
        case "find": return command.contains("-delete") || command.contains("-exec") ? .changes : .lookOnly
        case "node", "bun", "python3", "swift", "claude":
            return ["-v", "--version", "-V"].contains(second) ? .lookOnly : .changes
        default: return lookOnlyCommands.contains(first) ? .lookOnly : .changes
        }
    }

    /// Runs `command` with the user's login shell in `folder`. Output is trimmed to the last 20,000 characters.
    static func run(_ command: String, in folder: URL, timeout: TimeInterval = 900,
                    env extra: [String: String] = [:]) async -> (status: Int32, output: String) {
        let handle = Handle()
        return await withTaskCancellationHandler {
            await Task.detached { () -> (Int32, String) in
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/bin/zsh")
                p.arguments = ["-lc", command]
                p.currentDirectoryURL = folder
                var env = ProcessInfo.processInfo.environment
                env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + NSHomeDirectory() + "/.local/bin:" + (env["PATH"] ?? "")
                env["NONINTERACTIVE"] = "1"   // Homebrew: don't wait for input
                env["CI"] = "1"
                for (k, v) in extra { env[k] = v }
                p.environment = env
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                p.standardInput = FileHandle.nullDevice
                handle.process = p
                do { try p.run() } catch { return (-1, error.localizedDescription) }
                let timedOut = Flag()
                let killer = DispatchWorkItem { if p.isRunning { timedOut.set(); p.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                killer.cancel()
                var text = String(decoding: data, as: UTF8.self)
                if text.count > 20_000 { text = "[…earlier output trimmed…]\n" + String(text.suffix(20_000)) }
                // Killed by a signal: either the timeout above or the user stopping it. Neither is a real failure.
                if p.terminationReason == .uncaughtSignal {
                    return timedOut.isSet ? (-2, "[Timed out after \(Int(timeout))s]\n" + text)
                                          : (-3, "[Stopped before it finished]\n" + text)
                }
                return (p.terminationStatus, text)
            }.value
        } onCancel: {
            handle.process?.terminate()
        }
    }
}
