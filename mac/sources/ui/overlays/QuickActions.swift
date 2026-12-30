// Quick actions next to selected text: select text in any app and a small glass row appears
// above it — Fix, Shorter, Translate (replace in place), Reply, Ask (open the bar).
import AppKit
import SwiftUI

@MainActor
final class BubbleModel: ObservableObject {
    enum State: Equatable { case idle, working(String), done(String), failed(String) }
    @Published var state = State.idle
}

@MainActor
final class QuickActions {
    static let shared = QuickActions()

    enum Kind: String, CaseIterable {
        case fix = "Fix", shorter = "Shorter", translate = "Translate", reply = "Reply", ask = "Ask…"
        var instruction: String {
            switch self {
            case .fix: return "Fix the grammar, spelling and clarity of this text, keeping the author's voice, meaning and language."
            case .shorter: return "Make this text shorter and clearer, keeping its meaning and language."
            case .translate: return "Translate this text into English. If it is already English, translate it into the language the user's rules or memory name for translations; if none is named, return it unchanged."
            default: return ""
            }
        }
    }

    private let model = BubbleModel()
    private var panel: NSPanel?
    private var monitor: Any?
    private var target: NSRunningApplication?
    private var targetTitle: String?
    private var selection = ""
    private var hideWork: DispatchWorkItem?

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp, .leftMouseDown, .keyDown, .scrollWheel]) { [weak self] e in
            MainActor.assumeIsolated { self?.handle(e) }
        }
    }

    private func handle(_ e: NSEvent) {
        if e.type == .leftMouseUp {
            guard Store.shared.quickActionsOn, AXIsProcessTrusted() else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                MainActor.assumeIsolated { self.check() }
            }
        } else if case .working = model.state {
            // keep the bubble while working
        } else {
            hide()
        }
    }

    private func check() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        let info = Mac.selectionInfo(app)
        guard let text = info.text, text.trimmed.count >= 12, text.count <= 20_000 else { return }
        guard !Store.shared.isBlocked(app: app.localizedName ?? "", title: info.title) else { return }
        target = app
        targetTitle = info.title
        selection = text
        model.state = .idle
        show(near: info.rect)
    }

    private func show(near rect: NSRect?) {
        if panel == nil {
            let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 60),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.level = .popUpMenu
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.isReleasedWhenClosed = false
            let host = NSHostingController(rootView: BubbleView(model: model) { [weak self] kind in self?.perform(kind) })
            host.sizingOptions = [.preferredContentSize]
            p.contentViewController = host
            panel = p
        }
        guard let panel else { return }
        let size = panel.frame.size
        let mouse = NSEvent.mouseLocation
        var origin = rect.map { NSPoint(x: $0.minX - 10, y: $0.maxY + 4) } ?? NSPoint(x: mouse.x - 20, y: mouse.y + 14)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main {
            let f = screen.visibleFrame
            origin.x = min(max(origin.x, f.minX + 8), f.maxX - size.width - 8)
            if origin.y + size.height > f.maxY { origin.y = (rect?.minY ?? mouse.y) - size.height - 4 }
            origin.y = max(origin.y, f.minY + 8)
        }
        panel.setFrameOrigin(origin)
        panel.orderFrontRegardless()
        scheduleHide(after: 8)
    }

    private func scheduleHide(after seconds: Double) {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.hide() } }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    func hide() {
        hideWork?.cancel()
        panel?.orderOut(nil)
        model.state = .idle
    }

    private func perform(_ kind: Kind) {
        Store.shared.logEvent("quick_action", kind.rawValue, app: target?.localizedName ?? "")
        let app = target
        let appName = target?.localizedName ?? "the app"
        let text = selection
        switch kind {
        case .ask, .reply:
            hide()
            let session = AppDelegate.shared.session
            session.setContext(CapturedContext(app: app, appName: appName, windowTitle: targetTitle, selection: text))
            AppDelegate.shared.show(tab: nil)
            if kind == .reply, let cmd = commands.first(where: { $0.name == "reply" }) { session.run(cmd, extra: "") }
        case .fix, .shorter, .translate:
            model.state = .working(kind == .fix ? "Fixing…" : kind == .shorter ? "Shortening…" : "Translating…")
            hideWork?.cancel()
            Task {
                do {
                    var system = "You rewrite text the user selected in another app. Output only the rewritten text: no quotes, no preamble, no notes. Keep line breaks and formatting style."
                    if let style = Store.shared.appStyle(app: appName, title: targetTitle) { system += "\nApp style: \(style)" }
                    let mem = Store.shared.memories.map { "- \($0.text)" }.joined(separator: "\n")
                    if !mem.isEmpty { system += "\nAbout the user:\n\(mem)" }
                    let rules = Store.shared.rules.filter(\.enabled).map { "- \($0.text)" }.joined(separator: "\n")
                    if !rules.isEmpty { system += "\nThe user's rules:\n\(rules)" }
                    let out = try await Claude.complete(system: system, user: "\(kind.instruction)\n\n<<<\n\(text)\n>>>")
                    panel?.orderOut(nil)
                    let pasted = await Mac.paste(out, into: app)
                    Store.shared.record("✨", "Quick \(kind.rawValue.lowercased()) in \(appName)")
                    model.state = .done(pasted ? "Done · ⌘Z to undo" : "Copied · press ⌘V")
                    panel?.orderFrontRegardless()
                    scheduleHide(after: 1.8)
                } catch {
                    model.state = .failed(error.localizedDescription)
                    scheduleHide(after: 4)
                }
            }
        }
    }
}

struct BubbleView: View {
    @ObservedObject var model: BubbleModel
    let action: (QuickActions.Kind) -> Void

    var body: some View {
        HStack(spacing: 2) {
            switch model.state {
            case .idle:
                Image(systemName: "sparkle").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                    .padding(.horizontal, 6)
                ForEach(QuickActions.Kind.allCases, id: \.self) { k in
                    Button { action(k) } label: {
                        Text(k.rawValue)
                            .font(.system(size: 12, weight: k == .fix ? .semibold : .regular))
                            .padding(.horizontal, 11)
                            .frame(height: 30)
                            .foregroundStyle(k == .fix ? Color.black : Color.white)
                            .background(Capsule().fill(k == .fix ? Color.white : Color.white.opacity(0.0001)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            case .working(let label):
                ProgressView().controlSize(.small).tint(.white).padding(.leading, 8)
                Text(label).font(.system(size: 12)).foregroundStyle(.white).padding(.horizontal, 8).frame(height: 30)
            case .done(let label):
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).padding(.leading, 8)
                Text(label).font(.system(size: 12)).foregroundStyle(.white).padding(.horizontal, 8).frame(height: 30)
            case .failed(let label):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).padding(.leading, 8)
                Text(label).font(.system(size: 12)).foregroundStyle(.white).lineLimit(2).padding(.horizontal, 8).frame(minHeight: 30)
            }
        }
        .padding(4)
        .background(Capsule().fill(Color.black.opacity(0.86)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        .padding(10)
        .fixedSize()
    }
}
