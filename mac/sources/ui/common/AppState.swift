// Window-wide UI state: the settings tabs, the selected tab, app notifications, and Markdown for answers.
import AppKit
import SwiftUI

extension Notification.Name {
    static let jarvisFocus = Notification.Name("jarvisFocus")
    static let jarvisShowTasks = Notification.Name("jarvisShowTasks")
    static let jarvisShowHistory = Notification.Name("jarvisShowHistory")
}

enum Tab: String, CaseIterable {
    case chat = "Chat", memory = "Memory", rules = "Rules", history = "History", usage = "Usage", settings = "Settings"
    case commands = "Commands", apps = "Apps", routines = "Routines", leads = "Leads", improve = "Improve"
}

@MainActor
final class UIState: ObservableObject {
    static let shared = UIState()
    @Published var tab: Tab = .chat
}

func md(_ raw: String) -> AttributedString {
    let s = raw.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
        let t = line.drop(while: { $0 == " " })
        let indent = String(repeating: "    ", count: (line.count - t.count) / 2)
        if t.hasPrefix("- ") || t.hasPrefix("* ") { return indent + "•  " + t.dropFirst(2) }
        return String(line)
    }.joined(separator: "\n")
    return (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
        ?? AttributedString(s)
}
