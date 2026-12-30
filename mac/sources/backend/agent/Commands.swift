// The / commands in the bar: the built-in ones plus the user's own custom commands.
import AppKit

struct Command: Identifiable {
    enum Action { case prompt(String), custom(String), screen, clipboard, newChat, tab(Tab), studyMode, sidePane, recent, tasks }
    var id: String { name }
    let name: String
    let hint: String
    let action: Action
}

let commands: [Command] = [
    Command(name: "summarize", hint: "Summarize the selected text", action: .prompt("Summarize {src} in 3–5 short bullet points.")),
    Command(name: "explain", hint: "Explain it simply", action: .prompt("Explain {src} simply. If it's an error or code, say what's wrong and how to fix it.")),
    Command(name: "reply", hint: "Draft a reply to it", action: .prompt("Write a reply to {src}. Output only the reply text.")),
    Command(name: "fix", hint: "Fix grammar and clarity", action: .prompt("Fix the grammar, spelling and clarity of {src}, keeping my voice and meaning. Output only the corrected text.")),
    Command(name: "shorter", hint: "Make it shorter", action: .prompt("Make {src} shorter and clearer. Output only the new text.")),
    Command(name: "translate", hint: "Translate (add a language)", action: .prompt("Translate {src} into English, or into the language I name. Output only the translation.")),
    Command(name: "screen", hint: "Ask about your screen", action: .screen),
    Command(name: "clipboard", hint: "Ask about what you copied", action: .clipboard),
    Command(name: "new", hint: "Start a new chat", action: .newChat),
    Command(name: "memory", hint: "What \(Brand.name) remembers", action: .tab(.memory)),
    Command(name: "rules", hint: "Your standing rules", action: .tab(.rules)),
    Command(name: "history", hint: "Everything \(Brand.name) did", action: .tab(.history)),
    Command(name: "usage", hint: "Usage and cost", action: .tab(.usage)),
    Command(name: "leads", hint: "Early users the lead finder found", action: .tab(.leads)),
    Command(name: "update", hint: "Change \(Brand.name) itself with Claude Code", action: .tab(.improve)),
    Command(name: "recent", hint: "Past chats: continue where you left off", action: .recent),
    Command(name: "side", hint: "Side pane on or off: dock \(Brand.name) on the right edge", action: .sidePane),
    Command(name: "tasks", hint: "Background tasks and routines running now", action: .tasks),
    Command(name: "study", hint: "Study mode on or off: blur the whole screen behind \(Brand.name)", action: .studyMode),
    Command(name: "claude", hint: "Ask Claude Code about your code (read-only)",
            action: .custom("Use ask_claude_code to answer my question about my code below. If I didn't name a folder, use my main code folder. Then give me the answer clearly, keeping the file paths.")),
    Command(name: "settings", hint: "API key and permissions", action: .tab(.settings)),
]

/// Built-in commands plus the ones you made in Settings → Commands.
@MainActor
func allCommands() -> [Command] {
    let mine = Store.shared.customCommands.compactMap { c -> Command? in
        let name = c.name.trimmed.lowercased().replacingOccurrences(of: "/", with: "").replacingOccurrences(of: " ", with: "-")
        guard !name.isEmpty, !c.prompt.trimmed.isEmpty else { return nil }
        return Command(name: name, hint: c.prompt.trimmed.clipped(60), action: .custom(c.prompt.trimmed))
    }
    return mine + commands
}
