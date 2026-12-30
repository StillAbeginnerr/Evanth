// Jarvis app shell: menu bar icon, global hotkeys, floating panel.
import AppKit
import Carbon
import SwiftUI

final class JarvisPanel: NSPanel {
    /// The bar's top edge stays here while the card grows or shrinks below it.
    var anchorTop: CGFloat?
    /// In study mode the bar stays centred on the screen whatever its width.
    var centerX: CGFloat?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        var r = frameRect
        if let top = anchorTop { r.origin.y = top - r.height }
        if let cx = centerX { r.origin.x = cx - r.width / 2 }
        super.setFrame(r, display: flag)
        invalidateShadow()
    }
    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        MainActor.assumeIsolated { AppDelegate.shared?.hideBackdrop() }
    }
    override func cancelOperation(_ sender: Any?) {
        MainActor.assumeIsolated {
            let session = AppDelegate.shared.session
            if session.busy { session.stop() } else { orderOut(nil) }
        }
    }
}

/// The blurred study-mode background. A stray click doesn't close Jarvis; it just puts you back in the bar.
/// Leaving study mode takes a deliberate Esc or ⌥Space.
final class BackdropView: NSVisualEffectView {
    override func mouseDown(with event: NSEvent) {
        MainActor.assumeIsolated {
            AppDelegate.shared.panel.makeKeyAndOrderFront(nil)
            NotificationCenter.default.post(name: .jarvisFocus, object: nil)
        }
    }
}

final class ActionItem: NSMenuItem {
    var handler: (() -> Void)?
    convenience init(_ title: String, key: String = "", _ handler: @escaping () -> Void) {
        self.init(title: title, action: #selector(fire), keyEquivalent: key)
        self.target = self
        self.handler = handler
    }
    @objc func fire() { handler?() }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate!
    let session = ChatSession()
    var panel: JarvisPanel!
    var statusItem: NSStatusItem!
    var hotKeys: [EventHotKeyRef?] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        buildMainMenu()
        buildPanel()
        buildMenu()
        registerHotKeys()
        QuickActions.shared.start()
        Mac.requestNotifications()
        Learning.shared.start()
        PhoneRelay.shared.start()
        PhoneServer.shared.start()
        Routines.shared.start()
        Announcer.shared.start()
        BriefingScheduler.shared.start()
        HUD.shared.start()
        WakeWord.shared.start()
        session.setContext(CapturedContext(app: NSWorkspace.shared.frontmostApplication,
                                           appName: NSWorkspace.shared.frontmostApplication?.localizedName ?? "No app"))
        // Test flags: `open -a Jarvis --args --show` opens the bar; `--demo` adds a sample answer.
        let args = CommandLine.arguments
        if args.contains("--demo") {
            session.add(.user, "what's on today?")
            session.add(.assistant, "**10:00** Call with Sam about pricing\n**14:30** Design review for the new dashboard\n**Today** Send the pricing deck (Sam asked for Friday)")
        }
        if args.contains("--show") || args.contains("--demo") {
            show(tab: nil)
        } else if !Auth.available {
            show(tab: .settings)
        }
    }

    private func buildPanel() {
        panel = JarvisPanel(contentRect: NSRect(x: 0, y: 0, width: 776, height: 120),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true  // macOS draws a real shadow that follows the glass edges
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        let host = NSHostingController(rootView: BarView(session: session))
        host.sizingOptions = [.preferredContentSize]
        host.view.wantsLayer = true
        host.view.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentViewController = host
    }

    // MARK: Dock and app menu

    /// Clicking the Dock icon opens the glass bar.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show(tab: nil)
        return false
    }

    /// The menu bar shown while Jarvis is the active app (also makes ⌘C / ⌘V work in its text fields).
    private func buildMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(ActionItem("Open \(Brand.name)") { [weak self] in self?.show(tab: nil) })
        appMenu.addItem(ActionItem("Daily report (copy)") { DailyReport.copy() })
        appMenu.addItem(.separator())
        appMenu.addItem(ActionItem("Settings…", key: ",") { [weak self] in self?.openSettings(.settings) })
        appMenu.addItem(ActionItem("Reset Bar Position") { [weak self] in self?.resetBarPosition() })
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Hide \(Brand.name)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"))
        appMenu.addItem(NSMenuItem(title: "Quit \(Brand.name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        edit.addItem(NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z"))
        edit.addItem(.separator())
        edit.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = edit
        main.addItem(editItem)

        let windowItem = NSMenuItem()
        let window = NSMenu(title: "Window")
        window.addItem(NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
        window.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        windowItem.submenu = window
        main.addItem(windowItem)
        NSApp.windowsMenu = window
        NSApp.mainMenu = main
    }

    // MARK: Settings window (Memory, Rules, History, Usage, Settings)

    private var settingsWindow: NSWindow?

    func openSettings(_ tab: Tab) {
        UIState.shared.tab = tab == .chat ? .memory : tab
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 580),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = Brand.name
            w.isReleasedWhenClosed = false
            // A see-through glass pane, like Spotlight: the desktop shows through, blurred.
            w.isOpaque = false
            w.backgroundColor = .clear
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            // Glass behind everything, set at the window level, with the SwiftUI view on top.
            let glass = NSVisualEffectView()
            glass.material = .hudWindow
            glass.blendingMode = .behindWindow
            glass.state = .active
            let host = NSHostingView(rootView: SettingsRoot())
            host.translatesAutoresizingMaskIntoConstraints = false
            glass.addSubview(host)
            NSLayoutConstraint.activate([
                host.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
                host.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
                host.topAnchor.constraint(equalTo: glass.topAnchor),
                host.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
            ])
            w.contentView = glass
            w.center()
            settingsWindow = w
        }
        panel.orderOut(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = BrandMark.menuBarImage()
        let menu = NSMenu()
        menu.addItem(ActionItem("Open \(Brand.name)  (⌥Space)") { [weak self] in self?.show(tab: nil) })
        menu.addItem(ActionItem("Stop current task  (⌥Esc)") { [weak self] in self?.session.stop() })
        menu.addItem(ActionItem("Daily report (copy)") { DailyReport.copy() })
        menu.addItem(ActionItem("Reset Bar Position") { [weak self] in self?.resetBarPosition() })
        menu.addItem(ActionItem("Side Pane On/Off") { [weak self] in
            UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: "sidePane"), forKey: "sidePane")
            self?.show(tab: nil)
            self?.updateBackdrop()
        })
        menu.addItem(.separator())
        for tab in [Tab.routines, .leads, .improve, .memory, .rules, .history, .usage, .settings] {
            menu.addItem(ActionItem(tab.rawValue + "…") { [weak self] in self?.openSettings(tab) })
        }
        menu.addItem(.separator())
        menu.addItem(ActionItem("Quit \(Brand.name)", key: "q") { NSApp.terminate(nil) })
        statusItem.menu = menu
    }

    // MARK: Panel

    /// The bar sits in the middle of the screen; answers grow downward from it.
    /// Opens where you last dragged the bar; otherwise in the center of the screen under the mouse.
    private var placing = false

    private func position() {
        let size = panel.frame.size
        var x: CGFloat
        var top: CGFloat
        let d = UserDefaults.standard
        panel.centerX = nil
        if d.bool(forKey: "studyMode") {
            // Study mode: a large bar near the top, centred, like a full-screen app.
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
            guard let f = screen?.frame else { return }
            panel.centerX = f.midX
            x = f.midX - size.width / 2
            top = f.maxY - f.height * 0.1
        } else if d.bool(forKey: "sidePane"), let vf = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame {
            // Side pane: docked to the right edge, full height, like a tucked-in overlay.
            panel.centerX = vf.maxX - size.width / 2 - 4
            x = vf.maxX - size.width - 4
            top = vf.maxY - 4
        } else if d.object(forKey: "barX") != nil,
           case let saved = NSPoint(x: d.double(forKey: "barX"), y: d.double(forKey: "barTop")),
           NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(NSPoint(x: saved.x + 40, y: saved.y - 40)) }) {
            x = saved.x
            top = saved.y
        } else {
            let mouse = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
            guard let f = screen?.frame else { return }
            x = f.midX - size.width / 2
            top = f.midY + 12 + 32  // true screen center: window padding + half the 64 pt bar
        }
        placing = true
        panel.anchorTop = top
        panel.setFrame(NSRect(x: x, y: top - size.height, width: size.width, height: size.height), display: true)
        placing = false
    }

    func resetBarPosition() {
        UserDefaults.standard.removeObject(forKey: "barX")
        UserDefaults.standard.removeObject(forKey: "barTop")
        if panel.isVisible { position() }
    }

    func show(tab: Tab?) {
        if let tab, tab != .chat {
            openSettings(tab)
            return
        }
        if !panel.isVisible { position() }
        if UserDefaults.standard.bool(forKey: "studyMode") { showBackdrop() }
        panel.makeKeyAndOrderFront(nil)
        NotificationCenter.default.post(name: .jarvisFocus, object: nil)
    }

    // MARK: Study mode: blur and dim the whole screen behind the bar

    private var backdrop: NSWindow?

    func updateBackdrop() {
        if panel.isVisible { position() }
        if UserDefaults.standard.bool(forKey: "studyMode") && panel.isVisible { showBackdrop() } else { hideBackdrop() }
        panel.makeKey()
    }

    private func showBackdrop() {
        let screen = NSScreen.screens.first { $0.frame.intersects(panel.frame) } ?? NSScreen.main
        guard let frame = screen?.frame else { return }
        if backdrop == nil {
            let w = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            // Above the Dock and the menu bar, so the whole screen is blurred.
            w.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            w.isReleasedWhenClosed = false
            let blur = BackdropView()
            blur.material = .fullScreenUI
            blur.blendingMode = .behindWindow
            blur.state = .active
            let dim = NSView()
            dim.wantsLayer = true
            dim.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.18).cgColor
            dim.autoresizingMask = [.width, .height]
            blur.addSubview(dim)
            w.contentView = blur
            dim.frame = blur.bounds
            backdrop = w
        }
        backdrop?.setFrame(frame, display: true)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        backdrop?.alphaValue = 0
        backdrop?.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.2; backdrop?.animator().alphaValue = 1 }
    }

    func hideBackdrop() {
        backdrop?.orderOut(nil)
        panel?.level = .floating
    }

    /// Show the panel without taking keyboard focus from the app Jarvis is working in.
    func showPassive() {
        if !panel.isVisible { position() }
        panel.orderFrontRegardless()
    }

    // MARK: Hotkeys: ⌥Space open, ⌥⇧Space summarize selection, ⌥Esc stop

    private func registerHotKeys() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { MainActor.assumeIsolated { AppDelegate.shared.hotKey(id) } }
            return noErr
        }, 1, &spec, nil, nil)
        register(1, UInt32(kVK_Space), UInt32(optionKey))
        register(2, UInt32(kVK_Space), UInt32(optionKey | shiftKey))
        register(3, UInt32(kVK_Escape), UInt32(optionKey))
    }

    private func register(_ id: UInt32, _ key: UInt32, _ mods: UInt32) {
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x4A52_5653), id: id)  // "JRVS"
        RegisterEventHotKey(key, mods, hkID, GetApplicationEventTarget(), 0, &ref)
        hotKeys.append(ref)
    }

    func hotKey(_ id: UInt32) {
        if id == 3 {
            session.stop()
            Routines.shared.stopAll()
            BackgroundTasks.shared.tasks.filter { $0.finished == nil }.forEach { BackgroundTasks.shared.stop($0) }
            return
        }
        if id == 1 && panel.isKeyWindow {
            panel.orderOut(nil)
            return
        }
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            session.setContext(Mac.capture(copyFallback: id == 2))
        }
        show(tab: nil)
        if id == 2 { session.summarizeSelection() }
    }
}

extension AppDelegate: NSWindowDelegate {
    /// Like Spotlight: clicking elsewhere hides the bar, unless Jarvis is in the middle of a task.
    /// You dragged the bar: remember the spot and keep the card growing down from it.
    func windowDidMove(_ notification: Notification) {
        guard (notification.object as? NSWindow) === panel, !placing, panel.centerX == nil else { return }
        panel.anchorTop = panel.frame.maxY
        UserDefaults.standard.set(Double(panel.frame.minX), forKey: "barX")
        UserDefaults.standard.set(Double(panel.frame.maxY), forKey: "barTop")
    }

    func windowDidResignKey(_ notification: Notification) {
        guard (notification.object as? NSWindow) === panel, !session.busy,
              !UserDefaults.standard.bool(forKey: "studyMode"),  // study mode: only Esc or ⌥Space closes
              !UserDefaults.standard.bool(forKey: "sidePane") else { return }  // the side pane stays docked
        panel.orderOut(nil)
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)  // show in the Dock like other apps
    app.run()
}
