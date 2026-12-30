// Reopens the chat the user left, so a relaunch doesn't lose the conversation.
import Foundation

extension ChatModel {
    private static let lastChatKey = "lastChatId"

    /// Saves the chat id so the next launch can reopen it.
    static func rememberLast(_ id: String?) {
        UserDefaults.standard.set(id, forKey: lastChatKey)
    }

    /// Reopens the last chat at launch, if one was saved.
    func restoreLast() {
        guard let id = UserDefaults.standard.string(forKey: Self.lastChatKey), !id.isEmpty else { return }
        restoring = true
        chatId = id
        startPolling()
    }

    /// Keeps the unsent text so it can be sent again with one tap.
    func sendFailed(_ text: String, _ attachments: [Attachment], _ error: Error) {
        failedSend = FailedSend(text: text, attachments: attachments)
        self.error = "Couldn't send. \(error.localizedDescription)"
        Haptics.warning()
    }
}
