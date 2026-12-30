// Talking to macOS: context, clipboard, screenshots, keyboard and mouse, permissions.
import AppKit
import ApplicationServices
import UserNotifications

struct CapturedContext {
    var app: NSRunningApplication?
    var appName = "No app"
    var windowTitle: String?
    var selection: String?
}

struct JarvisError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

/// A screenshot of the target window, and where that window is on screen (for click_at).
struct Shot {
    let base64: String
    let bounds: CGRect
    let width: Int
    let height: Int
}

enum Mac {
    // MARK: Permissions

    static var accessibilityTrusted: Bool { AXIsProcessTrusted() }
    static func requestAccessibility() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
    static var screenTrusted: Bool { CGPreflightScreenCaptureAccess() }
    static func requestScreen() { _ = CGRequestScreenCaptureAccess() }
    /// Quit and reopen Jarvis, e.g. so a newly granted permission takes effect.
    static func relaunch() {
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }

    static func openPrivacy(_ pane: String) {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(u)
        }
    }

    // MARK: Accessibility helpers

    static func axValue(_ el: AXUIElement, _ attr: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, attr as CFString, &v) == .success ? v : nil
    }
    static func axString(_ el: AXUIElement, _ attr: String) -> String? { axValue(el, attr) as? String }
    static func axElement(_ el: AXUIElement, _ attr: String) -> AXUIElement? {
        guard let v = axValue(el, attr), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    static let chromium: Set<String> = [
        "com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser",
    ]

    /// Electron and Chromium apps only expose their UI to Accessibility when asked.
    static func enableAX(for app: NSRunningApplication) {
        let el = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetAttributeValue(el, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        if let b = app.bundleIdentifier, chromium.contains(b) {
            AXUIElementSetAttributeValue(el, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
    }

    // MARK: Context

    static func capture(copyFallback: Bool) -> CapturedContext {
        let app = NSWorkspace.shared.frontmostApplication
        var ctx = CapturedContext(app: app, appName: app?.localizedName ?? "No app")
        guard let app, AXIsProcessTrusted() else { return ctx }
        enableAX(for: app)
        let appEl = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appEl, 0.5)
        if let win = axElement(appEl, kAXFocusedWindowAttribute) {
            ctx.windowTitle = axString(win, kAXTitleAttribute)
        }
        if let focused = axElement(appEl, kAXFocusedUIElementAttribute),
           let sel = axString(focused, kAXSelectedTextAttribute), !sel.trimmed.isEmpty {
            ctx.selection = sel
        }
        if ctx.selection == nil && copyFallback { ctx.selection = copySelection() }
        return ctx
    }

    /// Selected text in an app, where it is on screen (Cocoa coordinates) if the app says, and the window title.
    static func selectionInfo(_ app: NSRunningApplication) -> (text: String?, rect: NSRect?, title: String?) {
        enableAX(for: app)
        let appEl = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appEl, 0.3)
        let title = axElement(appEl, kAXFocusedWindowAttribute).flatMap { axString($0, kAXTitleAttribute) }
        guard let el = axElement(appEl, kAXFocusedUIElementAttribute),
              let text = axString(el, kAXSelectedTextAttribute), !text.trimmed.isEmpty else { return (nil, nil, title) }
        var rect: NSRect?
        if let range = axValue(el, kAXSelectedTextRangeAttribute) {
            var out: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(el, kAXBoundsForRangeParameterizedAttribute as CFString, range, &out) == .success,
               let out, CFGetTypeID(out) == AXValueGetTypeID() {
                var r = CGRect.zero
                if AXValueGetValue(out as! AXValue, .cgRect, &r), r.width > 1, r.height > 1 {
                    let h = NSScreen.screens.first?.frame.height ?? 0  // AX uses top-left origin
                    rect = NSRect(x: r.minX, y: h - r.maxY, width: r.width, height: r.height)
                }
            }
        }
        return (text, rect, title)
    }

    // MARK: Notifications, idle time, screen lock (for routines)

    static func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func notify(_ title: String, _ body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    /// Seconds since the last mouse or keyboard input.
    static var idleSeconds: Double {
        [CGEventType.mouseMoved, .keyDown, .leftMouseDown, .scrollWheel]
            .map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }
            .min() ?? 0
    }

    static var screenLocked: Bool {
        guard let d = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return d["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    static func clipboardText() -> String? {
        guard let s = NSPasteboard.general.string(forType: .string), !s.trimmed.isEmpty else { return nil }
        return s
    }

    /// For apps that don't expose selected text: press ⌘C, read it, then put the old clipboard back.
    static func copySelection() -> String? {
        let pb = NSPasteboard.general
        let saved = savePasteboard()
        let before = pb.changeCount
        postKey(8, flags: .maskCommand)  // C
        let deadline = Date().addingTimeInterval(0.5)
        while pb.changeCount == before && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
        let text = pb.changeCount != before ? pb.string(forType: .string) : nil
        if pb.changeCount != before { restorePasteboard(saved) }
        guard let text, !text.trimmed.isEmpty else { return nil }
        return text
    }

    static func savePasteboard() -> [[NSPasteboard.PasteboardType: Data]] {
        (NSPasteboard.general.pasteboardItems ?? []).map { item in
            var d: [NSPasteboard.PasteboardType: Data] = [:]
            for t in item.types { if let data = item.data(forType: t) { d[t] = data } }
            return d
        }
    }

    static func restorePasteboard(_ saved: [[NSPasteboard.PasteboardType: Data]]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        let items = saved.map { dict -> NSPasteboardItem in
            let it = NSPasteboardItem()
            for (t, d) in dict { it.setData(d, forType: t) }
            return it
        }
        if !items.isEmpty { pb.writeObjects(items) }
    }

    // MARK: Acting in other apps

    /// Hide Jarvis's panel so keystrokes reach the target app, then bring that app forward.
    @MainActor static func focus(_ app: NSRunningApplication?) async {
        AppDelegate.shared.panel.orderOut(nil)
        app?.activate()
        try? await Task.sleep(for: .milliseconds(350))
    }

    /// Paste text into the app the user was in. Returns false if it could only copy.
    @MainActor static func paste(_ text: String, into app: NSRunningApplication?) async -> Bool {
        let pb = NSPasteboard.general
        guard AXIsProcessTrusted() else {
            pb.clearContents()
            pb.setString(text, forType: .string)
            return false
        }
        let saved = savePasteboard()
        pb.clearContents()
        pb.setString(text, forType: .string)
        await focus(app)
        postKey(9, flags: .maskCommand)  // V
        try? await Task.sleep(for: .milliseconds(800))
        restorePasteboard(saved)
        return true
    }

    static func postKey(_ code: CGKeyCode, flags: CGEventFlags = []) {
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
            usleep(12_000)
        }
    }

    /// Types text as keyboard input. Line breaks become Return.
    static func typeText(_ text: String) {
        let src = CGEventSource(stateID: .combinedSessionState)
        let lines = text.components(separatedBy: "\n")
        for (n, line) in lines.enumerated() {
            let utf16 = Array(line.utf16)
            var i = 0
            while i < utf16.count {
                let chunk = Array(utf16[i..<min(i + 16, utf16.count)])
                for down in [true, false] {
                    let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down)
                    e?.flags = []
                    chunk.withUnsafeBufferPointer { e?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: $0.baseAddress) }
                    e?.post(tap: .cghidEventTap)
                }
                i += 16
                usleep(10_000)
            }
            if n < lines.count - 1 { postKey(36) }
        }
    }

    static let keyCodes: [String: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
        "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23,
        "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34,
        "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46,
        ".": 47, "`": 50, "return": 36, "enter": 36, "tab": 48, "space": 49, "delete": 51, "backspace": 51,
        "escape": 53, "esc": 53, "forwarddelete": 117, "home": 115, "end": 119, "pageup": 116,
        "pagedown": 121, "left": 123, "right": 124, "down": 125, "up": 126,
    ]

    /// Presses a shortcut like "cmd+shift+t" or "return".
    static func pressKeys(_ combo: String) throws {
        var flags: CGEventFlags = []
        var key: CGKeyCode?
        for part in combo.lowercased().split(separator: "+").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            switch part {
            case "cmd", "command", "⌘": flags.insert(.maskCommand)
            case "shift", "⇧": flags.insert(.maskShift)
            case "opt", "option", "alt", "⌥": flags.insert(.maskAlternate)
            case "ctrl", "control", "⌃": flags.insert(.maskControl)
            default:
                guard let code = keyCodes[part] else { throw JarvisError("Unknown key \"\(part)\".") }
                key = code
            }
        }
        guard let key else { throw JarvisError("No key given in \"\(combo)\".") }
        postKey(key, flags: flags)
    }

    static func click(at p: CGPoint) {
        let src = CGEventSource(stateID: .combinedSessionState)
        CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        usleep(60_000)
        CGEvent(mouseEventSource: src, mouseType: .leftMouseDown, mouseCursorPosition: p, mouseButton: .left)?
            .post(tap: .cghidEventTap)
        usleep(40_000)
        CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: p, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }

    // MARK: Screenshots

    static func screenshot(of app: NSRunningApplication?) throws -> Shot {
        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()
            throw JarvisError("\(Brand.name) needs Screen Recording permission. Turn it on in System Settings → Privacy & Security → Screen Recording, then reopen Jarvis.")
        }
        let path = NSTemporaryDirectory() + "jarvis-\(UUID().uuidString).jpg"
        defer { try? FileManager.default.removeItem(atPath: path) }
        var args = ["-x", "-o", "-t", "jpg"]
        var bounds = CGDisplayBounds(CGMainDisplayID())
        if let pid = app?.processIdentifier, let w = frontWindow(pid) {
            args += ["-l", String(w.id)]
            bounds = w.bounds
        } else {
            args += ["-m"]
        }
        _ = run("/usr/sbin/screencapture", args + [path])
        _ = run("/usr/bin/sips", ["-Z", "1568", path])
        guard let data = FileManager.default.contents(atPath: path), !data.isEmpty,
              let rep = NSBitmapImageRep(data: data) else { throw JarvisError("Couldn't capture the screen.") }
        return Shot(base64: data.base64EncodedString(), bounds: bounds, width: rep.pixelsWide, height: rep.pixelsHigh)
    }

    static func frontWindow(_ pid: pid_t) -> (id: CGWindowID, bounds: CGRect)? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return nil }
        for w in list {
            guard (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
                  (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let n = (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
            return (n, r)
        }
        return nil
    }

    @discardableResult
    static func run(_ path: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    // MARK: Launch at login (a LaunchAgent that opens the app)

    static var agentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents/local.jarvis.plist")
    }
    static var launchAtLogin: Bool { FileManager.default.fileExists(atPath: agentURL.path) }
    static func setLaunchAtLogin(_ on: Bool) {
        if on {
            let plist: [String: Any] = [
                "Label": "local.jarvis",
                "ProgramArguments": ["/usr/bin/open", "-a", Bundle.main.bundlePath],
                "RunAtLoad": true,
            ]
            (plist as NSDictionary).write(to: agentURL, atomically: true)
        } else {
            try? FileManager.default.removeItem(at: agentURL)
        }
    }
}
