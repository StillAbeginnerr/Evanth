// Asking before serious steps, and taking turns with other tasks for the mouse and keyboard.
import AppKit

@MainActor
extension ChatSession {
    /// Ordinary steps run straight away. Serious ones (send, post, delete, pay…) show a card and wait.
    func approve(_ desc: String, risky: Bool, protectedOverride: Bool? = nil, key: String? = nil) async -> Bool {
        if Task.isCancelled { return false }
        if !risky { return true }
        let protected = protectedOverride ?? isMoneyOrDelete(desc)
        // "Always allow" never covers payments, deletes, sends or posts, git push, rm, kill or uninstall.
        let alwaysKey = key.flatMap { k -> String? in protected || isMoneyOrDelete(desc) || AlwaysAllow.neverAllowed(desc + " " + k) ? nil : k }
        if let alwaysKey, store.isAlwaysAllowed(alwaysKey) {
            add(.activity, "✓ Always allowed: \(desc)")
            return true
        }
        if !protected, let until = store.allowUntil, until > Date() {
            add(.activity, "✓ Allowed for the hour: \(desc)")
            return true
        }
        if let routine {
            if !protected && routine.secretary { return true }
            needsAttention = true
            add(.error, "Skipped (needs your approval): \(desc)")
            return false
        }
        var item = ChatItem(role: .approval, text: desc)
        item.risky = risky
        item.canGrant = !protected
        item.alwaysKey = alwaysKey
        // Preview: what was typed in this task, and the window as it looks right now.
        if !typedThisTask.isEmpty {
            item.detail = typedThisTask.map { "“\($0.clipped(600))”" }.joined(separator: "\n\n")
        }
        if Mac.screenTrusted, let app = context.app,
           let shot = try? await background({ try Mac.screenshot(of: app) }),
           let data = Data(base64Encoded: shot.base64) {
            item.image = NSImage(data: data)
        }
        items.append(item)
        currentAssistant = nil
        tick += 1
        showPanel()
        NSSound(named: "Tink")?.play()
        onNeedsApproval?(desc)
        let d: Decision = await withCheckedContinuation { c in waiters[item.id] = c }
        if let i = items.firstIndex(where: { $0.id == item.id }) { items[i].status = d == .deny ? .denied : .allowed }
        if d == .deny { store.logEvent("denied", desc, app: context.appName) }
        if d == .allowHour {
            store.allowUntil = Date().addingTimeInterval(3600)
            store.record("🔓", "Allowed serious steps for 1 hour (except paying and deleting)")
        }
        return d != .deny
    }

    /// Returns false if the task was stopped while waiting; the caller must not touch the app then.
    func takeAppLane(_ app: NSRunningApplication?) async -> Bool {
        if !holdingLane {
            if AppLane.shared.isBusy { add(.activity, "⏳ Waiting: another task is using the apps") }
            guard await AppLane.shared.acquire() else { return false }
            if Task.isCancelled { AppLane.shared.release(); return false }
            holdingLane = true
        }
        await Mac.focus(app)
        return !Task.isCancelled
    }

    func releaseAppLane() {
        if holdingLane {
            holdingLane = false
            AppLane.shared.release()
        }
    }

    func settle(_ done: String) async {
        try? await Task.sleep(for: .milliseconds(600))
        releaseAppLane()
        showPanel()
        add(.activity, "✓ \(done)")
        store.record("🖱", done)
    }
}
