// Running the Claude Code command line headless: for /claude questions, code changes and self-update.
import AppKit

/// Runs the user's Claude Code headless (`claude -p`) in a folder and returns its answer.
enum ClaudeCodeCLI {
    final class Handle: @unchecked Sendable { var process: Process? }

    static func run(prompt: String, in folder: URL, allowedTools: String, budget: Int, write: Bool = false) async -> (ok: Bool, text: String, cost: Double) {
        guard let claude = SelfUpdate.claudePath else {
            return (false, "Claude Code isn't installed. Install it and sign in once by running `claude` in Terminal.", 0)
        }
        let handle = Handle()
        let out: (Int32, String) = await withTaskCancellationHandler {
            await Task.detached { () -> (Int32, String) in
                let p = Process()
                p.executableURL = URL(fileURLWithPath: claude)
                p.arguments = write
                    ? ["-p", prompt, "--permission-mode", "acceptEdits", "--allowedTools", allowedTools,
                       "--disallowedTools", "Bash(git push:*),Bash(git commit:*),Bash(git reset:*),Bash(git checkout:*),Bash(git switch:*),Bash(git rebase:*),Bash(git merge:*),Bash(git tag:*),Bash(git remote:*),Bash(git clean:*),Bash(git stash:*),Bash(git branch:*),Bash(gh:*)",
                       "--output-format", "json", "--max-budget-usd", String(budget)]
                    : ["-p", prompt, "--permission-mode", "dontAsk", "--allowedTools", allowedTools,
                       "--disallowedTools", "Edit,Write,NotebookEdit",
                       "--output-format", "json", "--max-budget-usd", String(budget)]
                p.currentDirectoryURL = folder
                var env = ProcessInfo.processInfo.environment
                env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + NSHomeDirectory() + "/.local/bin"
                p.environment = env
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                p.standardInput = FileHandle.nullDevice
                handle.process = p
                do { try p.run() } catch { return (-1, error.localizedDescription) }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                return (p.terminationStatus, String(decoding: data, as: UTF8.self))
            }.value
        } onCancel: {
            handle.process?.terminate()
        }
        if let data = out.1.data(using: .utf8), let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            let cost = obj["total_cost_usd"] as? Double ?? 0
            if obj["subtype"] as? String == "error_max_budget_usd" {
                return (false, "Claude Code reached its $\(budget) usage cap before finishing. Ask a narrower question.", cost)
            }
            let text = (obj["result"] as? String ?? "").trimmed
            if obj["is_error"] as? Bool == true || text.isEmpty {
                return (false, "Claude Code didn't finish: " + (text.isEmpty ? out.1.clipped(600) : text), cost)
            }
            return (true, text, cost)
        }
        return (false, "Claude Code didn't finish. If it isn't signed in, run `claude` once in Terminal.\n\n" + out.1.clipped(600), 0)
    }
}
