// "Hey Siri, ask Jarvis…", the Action button, Spotlight and Shortcuts.
// Uses the Mac's /ask endpoint, which answers in short plain text made for listening.
// Anything serious is still held for approval (open the app, or approve at the Mac).
// Titles here are read at build time, so they can't use Brand.name: they are worded without the product name,
// and Siri phrases use \(.applicationName) instead.
import AppIntents

struct AskJarvisIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask a Question"
    static let description = IntentDescription("Ask your Mac a question and hear the answer.")
    static let openAppWhenRun = false

    @Parameter(title: "Request", requestValueDialog: "What would you like to ask?")
    var request: String

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard let pairing = Pairing.load() else {
            let msg = "Open the \(Brand.name) app and pair it with your Mac first."
            return .result(value: msg, dialog: IntentDialog(stringLiteral: msg))
        }
        do {
            let answer = try await JarvisClient(pairing: pairing).ask(request).trimmingCharacters(in: .whitespacesAndNewlines)
            let spoken = answer.isEmpty ? "Done." : answer
            return .result(value: spoken, dialog: IntentDialog(stringLiteral: spoken))
        } catch {
            let msg = error.localizedDescription
            return .result(value: msg, dialog: IntentDialog(stringLiteral: msg))
        }
    }
}

/// Opens the app on the chat, e.g. from the Action button, ready to type.
struct OpenJarvisIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Chat"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult { .result() }
}

struct JarvisShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AskJarvisIntent(),
            phrases: ["Ask \(.applicationName)", "Ask \(.applicationName) something", "Tell \(.applicationName)", "Tell \(.applicationName) something"],
            shortTitle: "Ask a Question",
            systemImageName: "circle.circle"
        )
        AppShortcut(
            intent: OpenJarvisIntent(),
            phrases: ["Open \(.applicationName)"],
            shortTitle: "Open Chat",
            systemImageName: "bubble.left.and.text.bubble.right"
        )
    }
}
