// Pausing a chat when Claude Code hits its usage limit, with a status line that can be cancelled.
import AppKit

@MainActor
extension ChatSession {
    /// When Claude Code stopped at a usage or rate limit: save the task to continue after the reset and show when.
    /// Returns a note for Claude, or nil when this wasn't a limit (or the chat can't be continued).
    func pauseForLimit(_ text: String) -> String? {
        guard routine == nil, ClaudeLimit.isLimit(text),
              let p = AutoContinue.shared.pause(self, resetAt: ClaudeLimit.resetTime(in: text)) else { return nil }
        let line = AutoContinue.statusLine(p)
        items.append(ChatItem(role: .activity, text: line, autoContinueID: p.id))
        tick += 1
        return "Claude Code hit its usage limit. \(Brand.name) saved this task and will continue it automatically (\(line)). "
            + "Tell the user that in one short sentence and stop. Don't retry Claude Code now."
    }
}
