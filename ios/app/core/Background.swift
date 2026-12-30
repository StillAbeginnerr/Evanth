// Keeping you informed while the app isn't open: a background check that notifies you when Jarvis needs you,
// the widgets' data, and the Live Activity while Jarvis works.
// No push notifications (they need a paid developer account): iOS decides how often the background check runs,
// typically every 15 minutes to a few hours, so notifications can arrive late.
import ActivityKit
import BackgroundTasks
import Foundation
import UserNotifications
import WidgetKit

enum BackgroundRefresh {
    /// Must match BGTaskSchedulerPermittedIdentifiers in project.yml.
    static let id = "local.jarvis.phone.refresh"

    /// Call once at launch, before the app finishes launching.
    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: nil) { task in
            nonisolated(unsafe) let task = task
            schedule()
            let work = Task {
                await run()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    static func schedule() {
        let req = BGAppRefreshTaskRequest(identifier: id)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }

    /// Fetches the Mac's status, updates the widgets and Live Activity, and notifies about new approvals.
    static func run() async {
        guard let pairing = Pairing.load() else { return }
        guard let status = try? await JarvisClient(pairing: pairing).status() else { return }
        await MainActor.run {
            Widgets.update(status)
            LiveActivityController.shared.update(status, canStart: false)
        }
        await Notifier.notifyNewApprovals(status)
        await Notifier.checkCompletions(JarvisClient(pairing: pairing))
    }
}

enum Notifier {
    private static let seenKey = "notifiedApprovals", cursorKey = "completionCursor"

    // MARK: Completions

    /// Which completions to announce, and the new cursor. The first check (no cursor) only sets the cursor,
    /// so a fresh install doesn't announce old work.
    static func newCompletions(_ feed: EventsFeed, cursor: Int?) -> (notify: [CompletionEvent], cursor: Int) {
        guard let cursor else { return ([], feed.latest) }
        let fresh = feed.events.filter { $0.seq > cursor }.sorted { $0.seq < $1.seq }
        return (fresh, max(cursor, feed.latest, fresh.last?.seq ?? 0))
    }

    /// The notification for one completion.
    static func content(for e: CompletionEvent) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        let what = e.kind == "routine" ? "Routine" : e.kind == "phone" ? "Chat" : "Task"
        switch e.status {
        case "needsYou": c.title = "\(e.title) needs you"
        case "stopped": c.title = "\(what) stopped: \(e.title)"
        case "failed": c.title = "\(what) didn't finish: \(e.title)"
        default: c.title = "\(what) done: \(e.title)"
        }
        c.body = e.summary.isEmpty ? "Open \(Brand.name) to see it." : e.summary
        // Two system sounds (no bundled file, no special entitlement): the usual chime when work ends,
        // the ringtone when Jarvis is waiting on you, so the two are told apart without looking.
        if e.status == "needsYou" {
            c.sound = .defaultRingtone
            c.badge = 1   // cleared when the app opens
        } else {
            c.sound = .default
        }
        c.threadIdentifier = "completions"
        c.userInfo = ["url": e.kind == "routine" ? "jarvis://routines" : "jarvis://status"]
        return c
    }

    /// Fetches the Mac's completions since last time and notifies about each new one.
    static func checkCompletions(_ client: JarvisClient) async {
        let defaults = SharedStore.defaults
        let cursor = defaults.object(forKey: cursorKey) as? Int
        guard let feed = try? await client.events(since: cursor) else { return }
        let (notify, next) = newCompletions(feed, cursor: cursor)
        defaults.set(next, forKey: cursorKey)
        for e in notify.suffix(5) {   // a burst after a long time away: the last five
            try? await UNUserNotificationCenter.current()
                .add(UNNotificationRequest(identifier: "done-\(e.seq)", content: content(for: e), trigger: nil))
        }
    }

    static func requestPermission() {
        #if DEBUG
        // Simulator screenshots: JARVIS_SCREENSHOTS=1 keeps the permission alert off the screen.
        if ProcessInfo.processInfo.environment["JARVIS_SCREENSHOTS"] == "1" { return }
        #endif
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    /// One notification per step waiting for you, never twice for the same one.
    static func notifyNewApprovals(_ status: MacStatus) async {
        let waiting = status.nowItems.filter(\.needsYou)
        let defaults = SharedStore.defaults
        var seen = defaults.stringArray(forKey: seenKey) ?? []   // oldest first, so trimming keeps the newest
        for item in waiting {
            let key = item.approval?.itemId ?? "\(item.id)|\(item.step)"
            guard !seen.contains(key) else { continue }
            seen.append(key)
            let content = UNMutableNotificationContent()
            content.title = "\(Brand.name) needs you"
            content.body = "\(item.title): \(item.approval?.text ?? item.step)"
            content.sound = .default
            content.userInfo = ["url": "jarvis://status"]
            content.threadIdentifier = "approvals"
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: key, content: content, trigger: nil))
        }
        defaults.set(Array(seen.suffix(100)), forKey: seenKey)   // the 100 newest
    }
}

enum Widgets {
    /// Saves what the widgets show, and asks them to redraw only when something visible changed.
    static func update(_ status: MacStatus) {
        let new = JarvisSnapshot(status: status)
        let old = SharedStore.snapshot
        SharedStore.snapshot = new
        let changed = old.map { o in
            o.headline != new.headline || o.battery != new.battery || o.nowTitle != new.nowTitle
                || new.updated.timeIntervalSince(o.updated) > 15 * 60
        } ?? true
        if changed { reload() }
    }

    static func reload() { WidgetCenter.shared.reloadAllTimelines() }
}

/// The Live Activity: starts when Jarvis begins working on the Mac (while the app is open), updates as it goes,
/// and ends when nothing is running. iOS only lets an app start one from the foreground.
@MainActor
final class LiveActivityController {
    static let shared = LiveActivityController()
    private var activity: Activity<JarvisActivityAttributes>?

    func update(_ status: MacStatus, canStart: Bool = true) {
        #if DEBUG
        if ProcessInfo.processInfo.environment["JARVIS_SCREENSHOTS"] == "1" { return }   // keeps alerts off screenshots
        #endif
        let items = status.nowItems
        guard let first = items.first(where: \.needsYou) ?? items.first else { end(); return }
        let state = JarvisActivityAttributes.ContentState(
            title: first.title,
            step: first.needsYou ? (first.approval?.text ?? "Needs you") : first.step,
            needsYou: first.needsYou,
            count: items.count)
        let content = ActivityContent(state: state, staleDate: Date(timeIntervalSinceNow: 10 * 60))
        // One the user dismissed (or that ended) can't be updated: start a new one instead.
        if let a = activity, a.activityState != .active { activity = nil }
        if let a = activity ?? Activity<JarvisActivityAttributes>.activities.first(where: { $0.activityState == .active }) {
            activity = a
            // Activity is thread-safe but not marked Sendable.
            nonisolated(unsafe) let live = a
            Task { await live.update(content) }
        } else if canStart, ActivityAuthorizationInfo().areActivitiesEnabled {
            activity = try? Activity.request(attributes: JarvisActivityAttributes(macName: status.name), content: content)
        }
    }

    func end() {
        let all = Activity<JarvisActivityAttributes>.activities
        activity = nil
        for a in all {
            nonisolated(unsafe) let live = a
            Task { await live.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
