// The state of the small glowing ring at the top right: listening, working or speaking.
import AppKit
import Combine
import SwiftUI

@MainActor
final class HUD: ObservableObject {
    static let shared = HUD()
    enum Mode: Equatable { case idle, listening, working, speaking }
    @Published var mode: Mode = .idle
    @Published var level: Float = 0
    private var panel: NSPanel?
    private var timer: Timer?

    static var on: Bool { UserDefaults.standard.object(forKey: "hudOn") as? Bool ?? true }

    func start() {
        let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 72, height: 72),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.ignoresMouseEvents = true
        p.level = .statusBar
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.contentView = NSHostingView(rootView: RingView())
        panel = p
        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { _ in
            MainActor.assumeIsolated { HUD.shared.update() }
        }
    }

    private func update() {
        let wake = WakeWord.shared
        let dict = Dictation.shared
        let new: Mode
        if wake.capturing || dict.listening { new = .listening }
        else if Announcer.shared.speaking || Speaker.shared.speakingID != nil { new = .speaking }
        else if AppDelegate.shared.session.busy || BackgroundTasks.shared.active > 0 || !Routines.shared.running.isEmpty { new = .working }
        else { new = .idle }
        level = max(wake.level, dict.level)
        if new != mode { mode = new }
        guard let panel else { return }
        if Self.on && mode != .idle {
            if !panel.isVisible, let s = NSScreen.main {
                panel.setFrameOrigin(NSPoint(x: s.visibleFrame.maxX - 88, y: s.visibleFrame.maxY - 84))
                panel.orderFrontRegardless()
            }
        } else if panel.isVisible {
            panel.orderOut(nil)
        }
    }
}
