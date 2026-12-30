// App-wide state: the pairing, the Mac's status, the current chat, and acting on anything running on the Mac.
import Foundation
import LocalAuthentication
import Observation
import UIKit

@MainActor @Observable
final class AppModel {
    private(set) var pairing: Pairing?
    private(set) var client: JarvisClient?
    var status: MacStatus?
    var statusError: String?
    /// The Mac didn't answer the last status check, so screens show what's saved on this iPhone.
    var offline = false
    /// Problems approving or stopping something from the Mac tab (Face ID, connection).
    var nowError: String?
    /// Remembered, so the app reopens on the tab you left.
    var selectedTab: Tab = .chat {
        didSet { UserDefaults.standard.set(selectedTab.rawValue, forKey: Self.lastTabKey) }
    }
    let chat = ChatModel()
    let history = HistoryStore()
    @ObservationIgnored private var statusLoop: Task<Void, Never>?

    enum Tab: String, Hashable { case chat, today, routines, mac, details }
    private static let lastTabKey = "lastTab"

    init() {
        chat.app = self
        setPairing(Pairing.load())
        if pairing != nil {
            selectedTab = UserDefaults.standard.string(forKey: Self.lastTabKey).flatMap(Tab.init) ?? .chat
            chat.restoreLast()
            loadSaved()
        }
        #if DEBUG
        // Debug builds only, for simulator testing: pair from JARVIS_PAIR_LINK and open JARVIS_TAB.
        let env = ProcessInfo.processInfo.environment
        if let link = env["JARVIS_PAIR_LINK"], let p = Pairing(link: link) { p.save(); setPairing(p) }
        switch env["JARVIS_TAB"] {
        case "today": selectedTab = .today
        case "routines": selectedTab = .routines
        case "mac": selectedTab = .mac
        default: break
        }
        if let id = env["JARVIS_CHAT"], pairing != nil { chat.open(chatId: id) }
        #endif
    }

    private func setPairing(_ p: Pairing?) {
        pairing = p
        client = p.map(JarvisClient.init)
    }

    func pair(_ p: Pairing, keepChat: Bool = false) {
        p.save()
        setPairing(p)
        if !keepChat { chat.reset() }
        Haptics.success()
        Notifier.requestPermission()
        startStatusLoop()   // pairing happens while the app is open, so becameActive won't start it
    }

    func unpair() {
        stopStatusLoop()
        Pairing.forget()
        setPairing(nil)
        status = nil
        SharedStore.snapshot = nil
        Widgets.reload()
        LiveActivityController.shared.end()
        chat.reset()
        history.clear()
        OfflineCache.clear()
    }

    func refreshStatus() async {
        guard let client else { return }
        do {
            let s = try await client.status()
            // Only write what changed: every write redraws the tabs, and this runs every few seconds.
            if s != status { status = s }
            if statusError != nil { statusError = nil }
            if offline { offline = false }
            Widgets.update(s)
            LiveActivityController.shared.update(s)
            Task { await Notifier.checkCompletions(client) }   // doesn't hold the status loop or a button
        } catch {
            let message = error.localizedDescription
            if statusError != message { statusError = message }
            wentOffline()
        }
    }

    /// Keeps the status fresh while the app is open: every 4 s while Jarvis works, every 15 s otherwise.
    func startStatusLoop() {
        statusLoop?.cancel()
        statusLoop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshStatus()
                let working = !(self.status?.nowItems.isEmpty ?? true) || (self.status?.busy ?? false)
                try? await Task.sleep(for: .seconds(working ? 4 : 15))
            }
        }
    }

    func stopStatusLoop() { statusLoop?.cancel() }

    /// Called when the app comes to the front.
    func becameActive() {
        guard pairing != nil else { return }
        startStatusLoop()
        BackgroundRefresh.schedule()
        Task { await history.refresh(client) }
        if let shared = SharedStore.sharedChatID {
            SharedStore.sharedChatID = nil
            selectedTab = .chat
            chat.open(chatId: shared)
        } else {
            Task { await chat.refresh() }
        }
    }

    /// Opens `jarvis://pair?…` links (camera app, QR scanner), `jarvis://status` (widgets, notifications: the Mac tab),
    /// `jarvis://routines` and `jarvis://briefing` (the daily notification: the Today tab).
    func open(_ url: URL) {
        if let p = Pairing(link: url.absoluteString) { pair(p); return }
        guard url.scheme == "jarvis" else { return }
        switch url.host {
        case "status", "mac": selectedTab = .mac
        case "routines": selectedTab = .routines
        case "briefing", "today": selectedTab = .today
        default: break
        }
    }

    // MARK: Anything running on the Mac

    /// Allowing needs Face ID (or the passcode); denying never does.
    func decide(_ item: NowItem, _ d: JarvisClient.Decision) async {
        guard let client, let id = item.serverID, let a = item.approval else { return }
        if d != .deny {
            switch await Auth.confirm(d == .allowHour ? "Allow \(Brand.name) to do serious steps for 1 hour" : "Allow: \(a.text)") {
            case .allowed: break
            case .cancelled: return
            case .failed(let why): nowError = why; Haptics.warning(); return
            }
        }
        do {
            try await client.decide(now: id, item: a.itemId, d)
            nowError = nil
            d == .deny ? Haptics.warning() : Haptics.success()
        } catch {
            nowError = error.localizedDescription
        }
        Task { await refreshStatus() }   // the button frees up now; the list catches up in the background
    }

    /// "Always allow": only after Face ID or the passcode confirms it's the owner. Returns why it failed, or nil.
    /// Cancelling Face ID returns nil and sends nothing.
    func alwaysAllow(key: String, text: String) async -> String? {
        guard let client else { return JarvisError.notPaired.localizedDescription }
        switch await Auth.confirm("Always allow: \(text)") {
        case .allowed: break
        case .cancelled: return nil
        case .failed(let why): Haptics.warning(); return why
        }
        do {
            try await client.addAlwaysAllow(key: key)
            Haptics.success()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func stop(_ item: NowItem) async {
        guard let client, let id = item.serverID else { return }
        Haptics.warning()
        do { try await client.stop(now: id); nowError = nil } catch { nowError = error.localizedDescription }
        Task { await refreshStatus() }
    }
}

// MARK: - Chat

@MainActor @Observable
final class ChatModel {
    weak var app: AppModel?
    /// Remembered, so the app reopens the chat you left (see ChatModel+Restore.swift).
    var chatId: String? {
        didSet { if chatId != oldValue { Self.rememberLast(chatId) } }
    }
    var items: [ChatItem] = []
    var busy = false
    var macApp = ""
    var error: String?
    var sending = false
    /// The last message that didn't reach the Mac, so it can be sent again with one tap.
    var failedSend: FailedSend?
    /// Reopening the last chat at launch: if the Mac has forgotten it, start fresh without an error.
    @ObservationIgnored var restoring = false
    @ObservationIgnored private var poller: Task<Void, Never>?
    @ObservationIgnored private var seenApprovals = Set<String>()

    struct FailedSend {
        let text: String
        let attachments: [Attachment]
    }

    var pendingApproval: ChatItem? { items.last { $0.role == .approval && $0.status == .pending } }

    func reset() {
        poller?.cancel()
        chatId = nil
        items = []
        busy = false
        error = nil
        failedSend = nil
        restoring = false
        seenApprovals = []
    }

    /// Opens a chat started elsewhere (the Share extension).
    func open(chatId id: String) {
        reset()
        chatId = id
        busy = true
        startPolling()
    }

    func send(_ text: String, attachments: [Attachment] = []) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !(text.isEmpty && attachments.isEmpty), let client = app?.client else { return }
        sending = true
        failedSend = nil
        defer { sending = false }
        Haptics.tap()
        do {
            chatId = try await client.send(text, chatId: chatId, attachments: attachments)
            error = nil
        } catch JarvisError.notFound {
            // The Mac restarted and forgot this chat: start a new one with the same message.
            chatId = nil
            items = []
            do { chatId = try await client.send(text, chatId: nil) } catch { sendFailed(text, attachments, error); return }
        } catch {
            sendFailed(text, attachments, error)
            return
        }
        busy = true
        startPolling()
    }

    func resume(_ conversation: PastChat) async {
        guard let client = app?.client else { return }
        reset()
        sending = true   // the ring shows it's working while the Mac reopens the chat
        defer { sending = false }
        do {
            chatId = try await client.resume(conversation.id)
            startPolling()
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Clears the screen at once; the Mac is told in the background.
    func newChat() async {
        let old = chatId
        reset()
        if let old, let client = app?.client { Task { try? await client.newChat(chat: old) } }
    }

    func stop() async {
        guard let id = chatId, let client = app?.client else { return }
        Haptics.warning()
        try? await client.stop(chat: id)
        Task { await refresh() }
    }

    /// Shows the new rating at once; the poll brings back the Mac's copy.
    func rate(_ item: ChatItem, _ value: Int) async {
        guard let id = chatId, let client = app?.client else { return }
        Haptics.tap()
        let new = item.rating == value ? 0 : value
        if let i = items.firstIndex(where: { $0.id == item.id }) { items[i].rating = new }
        try? await client.rate(chat: id, item: item.id, value: new)
    }

    /// Allowing needs Face ID (or the passcode); denying never does. When it can't confirm, it says why.
    func decide(_ item: ChatItem, _ d: JarvisClient.Decision) async {
        guard let id = chatId, let client = app?.client else { return }
        if d != .deny {
            let why = d == .allowHour ? "Allow \(Brand.name) to do serious steps for 1 hour" : "Allow: \(item.text)"
            switch await Auth.confirm(why) {
            case .allowed: break
            case .cancelled: return
            case .failed(let message): error = message; Haptics.warning(); return
            }
        }
        do {
            try await client.decide(chat: id, item: item.id, d)
            error = nil
            d == .deny ? Haptics.warning() : Haptics.success()
            Task { await refresh() }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func startPolling() {
        poller?.cancel()
        poller = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                // Fast while Jarvis works or waits for you; slower once it's done.
                let fast = self.busy || self.pendingApproval != nil
                try? await Task.sleep(for: .milliseconds(fast ? 600 : 3000))
            }
        }
    }

    func stopPolling() { poller?.cancel() }

    func refresh() async {
        guard let id = chatId, let client = app?.client else { return }
        do {
            let s = try await client.chat(id)
            let wasBusy = busy
            restoring = false
            // Only write what changed: this runs every 0.6 s while Jarvis works, and each write redraws the chat.
            if s.items != items { items = s.items }
            if s.busy != busy { busy = s.busy }
            if s.app != macApp { macApp = s.app }
            if error != nil { error = nil }
            if let a = pendingApproval, !seenApprovals.contains(a.id) {
                seenApprovals.insert(a.id)
                Haptics.warning()
            }
            if wasBusy && !s.busy { Haptics.success() }
        } catch JarvisError.notFound {
            stopPolling()
            busy = false
            if restoring {
                restoring = false
                items = []
            } else {
                error = "\(Brand.name) on the Mac restarted, so this chat ended. Your next message starts a new one."
            }
            chatId = nil
        } catch {
            let message = error.localizedDescription
            if self.error != message { self.error = message }
            showSaved()   // the Mac is away: keep the chat on screen from the saved copy
        }
    }
}

// MARK: - Face ID and haptics

enum Auth {
    enum Outcome: Equatable {
        case allowed
        case cancelled
        case failed(String)
    }

    /// Face ID, falling back to the passcode. Says why when it can't confirm, so Allow never fails silently.
    static func confirm(_ reason: String) async -> Outcome {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            return .failed("This iPhone has no passcode or Face ID, so it can't approve steps. Set a passcode in Settings → Face ID & Passcode, or approve at the Mac.")
        }
        do {
            return try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
                ? .allowed : .failed("Couldn't confirm it's you. Try again.")
        } catch let e as LAError {
            switch e.code {
            case .userCancel, .appCancel, .systemCancel: return .cancelled
            case .biometryLockout: return .failed("Face ID is locked after too many tries. Unlock the iPhone with your passcode, then try again.")
            case .passcodeNotSet: return .failed("Set a passcode in Settings → Face ID & Passcode to approve steps from this iPhone.")
            default: return .failed("Couldn't confirm it's you: \(e.localizedDescription)")
            }
        } catch {
            return .failed("Couldn't confirm it's you: \(error.localizedDescription)")
        }
    }
}

@MainActor
enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}
