// What the bar's buttons and commands do to a chat: run a / command, summarize, rate, copy and paste.
import AppKit

@MainActor
extension ChatSession {
    func run(_ cmd: Command, extra: String) {
        let shown = "/\(cmd.name)" + (extra.isEmpty ? "" : " \(extra)")
        store.logEvent("command", cmd.name, app: context.appName)
        switch cmd.action {
        case .prompt(let template):
            var source = "the selected text"
            if context.selection == nil {
                guard Mac.clipboardText() != nil else {
                    add(.error, "Select some text (or copy it) first.")
                    return
                }
                attachClipboard = true
                source = "the clipboard text"
            }
            var q = template.replacingOccurrences(of: "{src}", with: source)
            if !extra.isEmpty { q += "\nExtra instruction: \(extra)" }
            send(q, display: shown)
        case .custom(let prompt):
            send(prompt + (extra.isEmpty ? "" : "\nExtra instruction: \(extra)"), display: shown)
        case .screen:
            send(extra.isEmpty ? "What's on my screen? Briefly explain the important part." : extra, display: shown, screen: true)
        case .clipboard:
            guard Mac.clipboardText() != nil else { add(.error, "The clipboard has no text."); return }
            attachClipboard = true
            send(extra.isEmpty ? "Help me with what I copied: explain or summarize it, whichever fits." : extra, display: shown)
        case .newChat:
            newChat()
        case .sidePane:
            let on = !UserDefaults.standard.bool(forKey: "sidePane")
            UserDefaults.standard.set(on, forKey: "sidePane")
            AppDelegate.shared.updateBackdrop()
        case .recent:
            NotificationCenter.default.post(name: .jarvisShowHistory, object: nil)
        case .tasks:
            NotificationCenter.default.post(name: .jarvisShowTasks, object: nil)
        case .studyMode:
            let on = !UserDefaults.standard.bool(forKey: "studyMode")
            UserDefaults.standard.set(on, forKey: "studyMode")
            AppDelegate.shared.updateBackdrop()
            add(.activity, on ? "Study mode on: the screen behind \(Brand.name) is blurred." : "Study mode off.")
        case .tab(let t):
            AppDelegate.shared.openSettings(t)
        }
    }

    func summarizeSelection() {
        guard context.selection != nil else {
            add(.error, "Select some text first, then press ⌥⇧Space.")
            return
        }
        if let cmd = commands.first(where: { $0.name == "summarize" }) { run(cmd, extra: "") }
    }

    /// 👍 / 👎 on an answer, remembered as a learning signal with the question it answered.
    func rate(_ id: UUID, _ value: Int) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].rating = items[i].rating == value ? 0 : value
        guard items[i].rating != 0 else { return }
        let question = items[..<i].last { $0.role == .user }?.text ?? ""
        store.logEvent(value > 0 ? "thumbs_up" : "thumbs_down", "Q: \(question.clipped(120)) | A: \(items[i].text.clipped(160))", app: context.appName)
    }

    func copy(_ text: String) {
        store.logEvent("copy", "", app: context.appName)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func paste(_ text: String) {
        let app = context.app
        let name = context.appName
        Task {
            if await Mac.paste(text, into: app) {
                store.record("📋", "Pasted \(text.count) characters into \(name)")
                store.logEvent("paste", "", app: name)
            } else {
                add(.error, "Copied to the clipboard. Allow Accessibility in Settings so \(Brand.name) can paste for you.")
            }
        }
    }
}
