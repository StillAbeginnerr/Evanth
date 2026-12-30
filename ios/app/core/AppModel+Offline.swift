// Working without the Mac: show what's saved on this iPhone at launch and while the Mac is away.
import Foundation

extension AppModel {
    /// At launch: the last known status and the open chat, straight from the phone, before the Mac answers.
    func loadSaved() {
        if status == nil { status = OfflineCache.load(MacStatus.self, OfflineCache.status)?.value }
        chat.showSaved()
    }

    /// The status check failed: keep what's on screen (or bring back the saved copy) and say it's saved data.
    func wentOffline() {
        if status == nil { status = OfflineCache.load(MacStatus.self, OfflineCache.status)?.value }
        if !offline { offline = true }
        chat.showSaved()
    }

    /// When the saved copy of a screen's data was made: shown in the offline banner.
    func savedDate(_ path: String) -> Date? { OfflineCache.savedDate(path) }

    /// Today's saved briefing, shown before (or instead of) the Mac's.
    func savedBriefing() -> Briefing? { OfflineCache.load(Briefing.self, OfflineCache.briefing)?.value }

    /// The saved chat list, shown before (or instead of) the Mac's.
    func savedChats() -> [PastChat] { OfflineCache.load([PastChat].self, OfflineCache.chats)?.value ?? [] }
}

extension ChatModel {
    /// Shows the saved copy of the open chat when nothing is on screen yet. Never replaces newer messages.
    func showSaved() {
        guard items.isEmpty, let id = chatId, let saved = OfflineCache.load(ChatState.self, OfflineCache.chat(id)) else { return }
        items = saved.value.items
        macApp = saved.value.app
    }
}
