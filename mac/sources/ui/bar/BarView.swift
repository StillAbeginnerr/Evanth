// The ⌥Space glass bar: a capsule that grows into a glass answer card (design 2).
import AppKit
import SwiftUI

struct BarView: View {
    @ObservedObject var session: ChatSession
    @State private var input = ""
    @State private var contentHeight: CGFloat = 0
    @State private var showHistory = false
    @AppStorage("studyMode") private var studyMode = false
    @AppStorage("sidePane") private var sidePane = false
    @ObservedObject private var routines = Routines.shared
    private var side: Bool { sidePane && !studyMode }
    /// In the side pane the answer area fills the screen's height.
    private var paneHeight: CGFloat { max(300, (NSScreen.main?.visibleFrame.height ?? 900) - 64 - 24 - 12 - 120) }
    @State private var showTasks = false
    @ObservedObject private var background = BackgroundTasks.shared
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme
    private var rowFill: Color { ControlFill(dark: scheme == .dark).hover }
    @ObservedObject private var dictation = Dictation.shared
    @ObservedObject private var speaker = Speaker.shared
    @ObservedObject private var store = Store.shared
    @ObservedObject private var todayModel = TodayModel.shared

    private var matches: [Command] {
        guard input.hasPrefix("/"), !input.contains(" ") else { return [] }
        let word = input.dropFirst().lowercased()
        return allCommands().filter { word.isEmpty || $0.name.hasPrefix(word) }
    }

    private var lastAnswer: ChatItem? {
        guard let last = session.items.last, last.role == .assistant else { return nil }
        return last
    }

    var body: some View {
        VStack(spacing: 12) {
            bar
            if !showTasks && matches.isEmpty {
                ProcessStrip { showTasks = true; showHistory = false }
            }
            if !matches.isEmpty {
                palette
            } else if showTasks {
                TasksCard { showTasks = false }
            } else if showHistory {
                historyCard
            } else if session.items.isEmpty {
                homeCard
            } else if !session.items.isEmpty {
                card
            }
        }
        .padding(12)
        .frame(width: studyMode ? 1080 : (side ? 460 : 776))
        .fixedSize(horizontal: false, vertical: true)
        .onReceive(NotificationCenter.default.publisher(for: .jarvisFocus)) { _ in
            focused = true
            Task { await todayModel.refresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .jarvisShowTasks)) { _ in showTasks = true; showHistory = false }
        .onReceive(NotificationCenter.default.publisher(for: .jarvisShowHistory)) { _ in showHistory = true; showTasks = false }
        .onAppear {
            focused = true
            Task { await todayModel.refresh() }
        }
    }

    // The capsule
    private var bar: some View {
        HStack(spacing: 14) {
            JarvisRing(mode: session.busy ? .working : (dictation.listening ? .listening : .idle), size: 24)
            TextField(dictation.listening ? "Listening…" : "Ask \(Brand.name) · / for more", text: $input)
                .textFieldStyle(.plain)
                .font(.system(size: 20))
                .focused($focused)
                .onSubmit(submit)
                .onKeyPress(.tab) {
                    guard let m = matches.first else { return .ignored }
                    input = "/\(m.name) "
                    return .handled
                }
            if !background.tasks.isEmpty || !routines.running.isEmpty {
                Button { showTasks.toggle(); showHistory = false } label: {
                    let n = background.active + routines.running.count
                    GlassChip(text: n > 0 ? "\(n) running" : "Tasks")
                }
                .buttonStyle(.plain)
                .help("Background tasks")
            }
            if let sel = session.context.selection {
                GlassChip(text: "Selection · \(sel.count)") { session.context.selection = nil }
            }
            if session.attachScreen { GlassChip(text: "Screen") { session.attachScreen = false } }
            if session.attachClipboard { GlassChip(text: "Clipboard") { session.attachClipboard = false } }
            if let until = store.allowUntil, until > Date() {
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    GlassChip(text: "Allowed · \(max(1, Int(until.timeIntervalSinceNow / 60))) min") { store.allowUntil = nil }
                        .help("Serious steps run without asking until then (never paying or deleting). Click × to stop.")
                }
            }
            if session.busy {
                IconButton(symbol: "stop.fill", help: "Stop (⌥Esc)") { session.stop() }
            }
            HStack(spacing: 4) {
                IconButton(symbol: studyMode ? "graduationcap.fill" : "graduationcap", active: studyMode,
                           help: studyMode ? "Study mode on · click to leave" : "Study mode: blur everything behind \(Brand.name)") {
                    studyMode.toggle()
                    AppDelegate.shared.updateBackdrop()
                }
                micButton
            }
        }
        .padding(.leading, 22)
        .padding(.trailing, 15)
        .frame(height: 64)
        .glass(Capsule())
    }

    // The answer card
    private var card: some View {
        VStack(alignment: .leading, spacing: 16) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        let segments = CardSegment.build(session.items)
                        ForEach(Array(segments.enumerated()), id: \.element.id) { i, seg in
                            switch seg {
                            case .item(let item):
                                BarItemView(item: item, session: session)
                                    .padding(.top, item.role == .user && i > 0 ? 12 : 0)
                                    .id(item.id)
                            case .process(let items):
                                ProcessGroup(items: items, live: session.busy && i == segments.count - 1).id(items[0].id)
                            case .sources(let hosts, let id):
                                SourceChips(hosts: hosts).id(id)
                            }
                        }
                        if session.busy, case .item(let last)? = segments.last, last.role == .user {
                            ProcessGroup(items: [ChatItem(role: .activity, text: "Working on it…")], live: true)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .frame(height: side ? paneHeight : min(max(contentHeight, 24), studyMode ? 640 : 460))
                .onChange(of: session.tick) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
            }
            HStack(spacing: 2) {
                if let answer = lastAnswer, !session.busy {
                    PillButton(title: "Paste into \(session.context.appName)  ↩", primary: true) { session.paste(answer.text) }
                        .padding(.trailing, 8)
                    IconButton(symbol: "doc.on.doc", size: 30, help: "Copy") { session.copy(answer.text) }
                    IconButton(symbol: "text.line.last.and.arrowtriangle.forward", size: 30, help: "Make it shorter") {
                        store.logEvent("shorter", "", app: session.context.appName)
                        session.send("Make that shorter.")
                    }
                    IconButton(symbol: speaker.speakingID == answer.id ? "speaker.slash" : "speaker.wave.2", size: 30,
                               help: speaker.speakingID == answer.id ? "Stop reading" : "Read aloud") {
                        speaker.toggle(answer.text, id: answer.id)
                    }
                    IconButton(symbol: answer.rating == 1 ? "hand.thumbsup.fill" : "hand.thumbsup", size: 30, help: "Good answer") {
                        session.rate(answer.id, 1)
                    }
                    IconButton(symbol: answer.rating == -1 ? "hand.thumbsdown.fill" : "hand.thumbsdown", size: 30,
                               help: "Bad answer: \(Brand.name) learns from this") { session.rate(answer.id, -1) }
                }
                Spacer()
                IconButton(symbol: "square.and.pencil", size: 30, help: "New chat") { session.newChat() }
                Text("esc").font(.system(size: 11, weight: .medium)).foregroundStyle(.tertiary).padding(.leading, 6)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 14)
        .glass(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(WorkingEdge(shape: RoundedRectangle(cornerRadius: 28, style: .continuous), active: session.busy))
        .animation(.easeOut(duration: 0.4), value: session.busy)
    }

    private var palette: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(matches.prefix(8))) { c in
                Button {
                    input = ""
                    session.run(c, extra: "")
                } label: {
                    HStack(spacing: 14) {
                        Text(c.name.capitalized).font(.system(size: 14, weight: .medium)).frame(width: 110, alignment: .leading)
                        Text(c.hint).font(.system(size: 13)).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 10).fill(c.id == matches.first?.id ? rowFill : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    // The mic: click (or ⌥M) to talk. Finish your sentence and pause, and it sends; trail off mid-sentence
    // and it waits, chimes once, then leaves the text for you. Click again to stop and edit first.
    private var micButton: some View {
        IconButton(symbol: dictation.listening ? "waveform" : "mic", tint: dictation.listening ? Color.red.opacity(0.85) : nil,
                   help: dictation.waitingForMore ? "Go on, I'm still listening (click to stop)" : dictation.listening ? "Stop listening" : "Dictate (⌥M)", action: toggleMic)
            .symbolEffect(.variableColor.iterative, isActive: dictation.listening)
            .scaleEffect(1 + CGFloat(dictation.level) * 0.1)
            .animation(.easeOut(duration: 0.1), value: dictation.level)
            .keyboardShortcut("m", modifiers: .option)
    }

    private func toggleMic() {
        if dictation.listening {
            dictation.stop(bySilence: false)
            return
        }
        let before = input.trimmed
        dictation.onText = { text in input = before.isEmpty ? text : before + " " + text }
        dictation.onFinish = { text, bySilence in
            WakeWord.shared.resume()
            if bySilence && !text.trimmed.isEmpty { submit() }
        }
        WakeWord.shared.pause()  // one microphone user at a time
        Task {
            if let error = await dictation.start() {
                session.add(.error, error)
                WakeWord.shared.resume()
            }
        }
    }

    private var recents: [Conversation] {
        var seen = Set<String>()
        return store.recentChats(limit: 20).filter { seen.insert(chatTitle($0).lowercased().prefix(48).description).inserted }
            .prefix(5).map { $0 }
    }

    private func chatTitle(_ c: Conversation) -> String {
        let first = c.turns.first { $0.role == "user" }?.text ?? "Chat"
        return first.replacingOccurrences(of: "\n", with: " ").clipped(80)
    }

    /// Time of the last message: "3:42 PM" today, "Dec 9, 3:42 PM" before that.
    private func finishedTime(_ d: Date) -> String {
        Calendar.current.isDateInToday(d) ? d.formatted(date: .omitted, time: .shortened)
            : d.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }

    private var hairline: some View {
        Rectangle().fill(Color.primary.opacity(0.08)).frame(height: 1).padding(.horizontal, 22)
    }

    /// The empty bar: today, recent chats and shortcuts in one glass card.
    private var homeCard: some View {
        let today = todayModel.hasAccess && todayModel.loaded
        return VStack(spacing: 0) {
            if today {
                TodayCard(ask: { q in input = ""; session.send(q) }, framed: false)
            }
            if !recents.isEmpty {
                if today { hairline }
                recentsList.padding(.horizontal, 10).padding(.vertical, 10)
            }
            if today || !recents.isEmpty { hairline }
            KeyHints().padding(.vertical, 13)
        }
        .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    // Past chats: shown when the bar opens empty, or from the clock button.
    private var historyCard: some View {
        recentsList
            .padding(10)
            .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private var recentsList: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(session.items.isEmpty ? "Continue where you left off" : "Past chats")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if showHistory {
                    Button("Close") { showHistory = false }.buttonStyle(.plain).font(.system(size: 12))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 4).padding(.bottom, 6)
            if recents.isEmpty {
                Text("No past chats yet.").font(.system(size: 13)).foregroundStyle(.secondary).padding(12)
            }
            ForEach(Array(recents.enumerated()), id: \.element.id) { i, c in
                Button {
                    session.resume(c)
                    showHistory = false
                    focused = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: i == 0 ? "arrow.uturn.backward" : "text.bubble")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(i == 0 ? Jv.cyan : Color.secondary)
                            .frame(width: 16)
                        Text(chatTitle(c)).font(.system(size: 14, weight: i == 0 ? .medium : .regular)).lineLimit(1)
                            .foregroundStyle(i == 0 ? Color.primary : Color.primary.opacity(0.85))
                        Spacer(minLength: 16)
                        if PhoneServer.shared.chatRunning(c.id) {
                            HStack(spacing: 5) {
                                ProgressView().controlSize(.mini)
                                Text("In progress").font(.system(size: 12, weight: .medium)).foregroundStyle(Jv.cyan)
                            }
                        } else {
                            Text("Finished · " + finishedTime(c.turns.last?.date ?? c.started))
                                .font(.system(size: 12)).foregroundStyle(.tertiary).monospacedDigit()
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(RoundedRectangle(cornerRadius: 10).fill(i == 0 ? rowFill : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func submit() {
        showHistory = false
        if input.trimmed.hasPrefix("&") {
            BackgroundTasks.shared.start(String(input.trimmed.dropFirst()), context: session.context)
            input = ""
            showTasks = true
            return
        }
        showTasks = false
        if dictation.listening { dictation.stop(bySilence: false) }
        let text = input.trimmed
        // Return on an empty bar pastes the last answer.
        if text.isEmpty {
            if let answer = lastAnswer, !session.busy { session.paste(answer.text) }
            return
        }
        guard !session.busy else { return }
        if text.hasPrefix("/") {
            let parts = text.dropFirst().split(separator: " ", maxSplits: 1)
            let word = parts.first.map { $0.lowercased() } ?? ""
            let extra = parts.count > 1 ? String(parts[1]) : ""
            let all = allCommands()
            if let cmd = all.first(where: { $0.name == word }) ?? all.first(where: { $0.name.hasPrefix(word) }) {
                input = ""
                session.run(cmd, extra: extra)
                return
            }
        }
        input = ""
        session.send(text)
    }
}
