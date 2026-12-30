// Tools that read and act in the user's apps through Accessibility, the keyboard and the mouse.
import AppKit

@MainActor
extension ChatSession {
    /// Reading and acting in the target app: read, look, click, type and press keys.
    func runAppTool(_ call: ToolCall) async throws -> [String: Any]? {
        let arg = call.arg, ok = call.ok, fail = call.fail, input = call.input, denied = ToolCall.denied
        let app = context.app, appName = context.appName, ui = self.ui
        func withShot(_ text: String) async -> Any {
            guard let app, let shot = try? await background({ try Mac.screenshot(of: app) }) else { return text }
            lastShot = shot
            return [["type": "text", "text": text], imageBlock(shot)]
        }
        switch call.name {
        case "read_window":
            guard let app else { return fail("There's no target app. Use open_app first.") }
            let text = try await background { try ui.read(app: app) }
            add(.activity, "👀 Read the \(appName) window")
            return ok(text)
        case "look_at_screen":
            let shot = try await background { try Mac.screenshot(of: app) }
            lastShot = shot
            add(.activity, "📷 Looked at \(appName)")
            store.record("📷", "Looked at the screen (\(appName))")
            return ok([imageBlock(shot), ["type": "text", "text": "Screenshot of \(appName), \(shot.width)×\(shot.height) pixels."]])
        case "click":
            let el = arg("element_id")
            let label = ui.label(el) ?? el
            let desc = "Click \(label) in \(appName)"
            guard await approve(desc, risky: isRisky(label),
                                key: AlwaysAllow.key("click", app?.bundleIdentifier ?? appName, label)) else { return fail(denied) }
            guard await takeAppLane(app) else { return fail("The user stopped the task.") }
            let r = try await background { try ui.press(el) }
            await settle(desc)
            return ok(await withShot(r + " Check the result with read_window."))
        case "set_text":
            let el = arg("element_id")
            let text = input["text"] as? String ?? ""
            let desc = "Type “\(text.clipped(120))” into \(ui.label(el) ?? el) in \(appName)"
            guard await approve(desc, risky: false) else { return fail(denied) }
            guard await takeAppLane(app) else { return fail("The user stopped the task.") }
            try await background { try ui.setText(el, text) }
            typedThisTask.append(text)
            await settle(desc)
            return ok(await withShot("Text entered."))
        case "type_text":
            let text = input["text"] as? String ?? ""
            let desc = "Type “\(text.clipped(120))” in \(appName)"
            guard await approve(desc, risky: text.contains("\n")) else { return fail(denied) }
            guard await takeAppLane(app) else { return fail("The user stopped the task.") }
            try await background { Mac.typeText(text) }
            typedThisTask.append(text)
            await settle(desc)
            return ok(await withShot("Typed."))
        case "press_keys":
            let keys = arg("keys")
            let desc = "Press \(keys) in \(appName)"
            let risky = keys.lowercased().contains("return") || keys.lowercased().contains("enter")
            guard await approve(desc, risky: risky) else { return fail(denied) }
            guard await takeAppLane(app) else { return fail("The user stopped the task.") }
            try await background { try Mac.pressKeys(keys) }
            await settle(desc)
            return ok(await withShot("Pressed \(keys)."))
        case "click_at":
            guard let shot = lastShot else { return fail("Take a screenshot with look_at_screen first.") }
            let x = (input["x"] as? NSNumber)?.doubleValue ?? -1
            let y = (input["y"] as? NSNumber)?.doubleValue ?? -1
            guard x >= 0, y >= 0, x <= Double(shot.width), y <= Double(shot.height) else {
                return fail("Point is outside the \(shot.width)×\(shot.height) screenshot.")
            }
            let target = arg("target")
            let desc = "Click \(target.isEmpty ? "a point" : target) in \(appName)"
            guard await approve(desc, risky: isRisky(target)) else { return fail(denied) }
            let p = CGPoint(x: shot.bounds.minX + x / Double(shot.width) * shot.bounds.width,
                            y: shot.bounds.minY + y / Double(shot.height) * shot.bounds.height)
            guard await takeAppLane(app) else { return fail("The user stopped the task.") }
            try await background { Mac.click(at: p) }
            await settle(desc)
            return ok("Clicked. The old screenshot is now out of date; take a new one to check.")
        default:
            return try await runOpenTool(call)
        }
    }

    /// Opening an app or a link; the app it opens becomes the target app.
    private func runOpenTool(_ call: ToolCall) async throws -> [String: Any]? {
        let arg = call.arg, ok = call.ok, fail = call.fail, denied = ToolCall.denied
        switch call.name {
        case "open_app":
            let appToOpen = arg("name")
            guard !appToOpen.isEmpty else { return fail("name is empty") }
            guard await approve("Open \(appToOpen)", risky: false) else { return fail(denied) }
            guard try await background({ Mac.run("/usr/bin/open", ["-a", appToOpen]) }) == 0 else {
                return fail("Couldn't find an app called \(appToOpen).")
            }
            try? await Task.sleep(for: .milliseconds(1200))
            if let a = NSWorkspace.shared.runningApplications.first(where: {
                $0.localizedName?.lowercased() == appToOpen.lowercased()
            }) {
                context.app = a
                context.appName = a.localizedName ?? appToOpen
                context.windowTitle = nil
            }
            await settle("Opened \(appToOpen)")
            return ok("\(appToOpen) is open and is now the target app.")
        case "open_url":
            guard let url = URL(string: arg("url")), let scheme = url.scheme?.lowercased(),
                  ["http", "https"].contains(scheme) else { return fail("Give a full http(s) URL.") }
            guard await approve("Open \(url.absoluteString.clipped(100))", risky: false) else { return fail(denied) }
            NSWorkspace.shared.open(url)
            try? await Task.sleep(for: .milliseconds(1500))
            if let appURL = NSWorkspace.shared.urlForApplication(toOpen: url),
               let bundle = Bundle(url: appURL)?.bundleIdentifier,
               let a = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first {
                context.app = a
                context.appName = a.localizedName ?? "Browser"
                context.windowTitle = nil
            }
            await settle("Opened \(url.host ?? url.absoluteString)")
            return ok("Opened in \(context.appName), which is now the target app.")
        default:
            return nil
        }
    }
}
