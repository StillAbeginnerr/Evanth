// What the app shares with its widgets and Share extension through the App Group.
import Foundation
#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

enum SharedStore {
    /// The App Group, from Info.plist (set by project.yml). Without it (an unsigned build), each target keeps its own copy.
    static var groupID: String? {
        let g = Bundle.main.object(forInfoDictionaryKey: "JarvisAppGroup") as? String
        return (g?.isEmpty == false && g?.contains("$(") == false) ? g : nil
    }

    static var defaults: UserDefaults { groupID.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    private static let snapshotKey = "snapshot", sharedChatKey = "sharedChat"

    static var snapshot: JarvisSnapshot? {
        get { defaults.data(forKey: snapshotKey).flatMap { try? JSONDecoder().decode(JarvisSnapshot.self, from: $0) } }
        set { defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: snapshotKey) }
    }

    /// A chat started from the Share extension, for the app to open next time.
    static var sharedChatID: String? {
        get { defaults.string(forKey: sharedChatKey) }
        set { defaults.set(newValue, forKey: sharedChatKey) }
    }
}

/// What the widgets show: the Mac at a glance, as of `updated`.
struct JarvisSnapshot: Codable, Equatable, Sendable {
    var macName: String
    var working: Bool
    var needsYou: Int
    var nowTitle: String?
    var nowStep: String?
    var battery: Int?
    var charging: Bool
    var todayCost: Double
    var updated: Date

    init(status s: MacStatus, now: Date = Date()) {
        let items = s.nowItems
        let first = items.first { $0.needsYou } ?? items.first
        macName = s.name
        working = s.busy || !items.isEmpty
        needsYou = items.filter(\.needsYou).count
        nowTitle = first?.title
        nowStep = first?.step
        battery = s.battery?.percent
        charging = s.battery?.charging ?? false
        todayCost = s.today
        updated = now
    }

    var headline: String { needsYou > 0 ? "Needs you" : working ? "Working" : "Ready" }
}

#if canImport(ActivityKit) && os(iOS)
/// The Live Activity while Jarvis works on the Mac: on the Lock Screen and in the Dynamic Island.
struct JarvisActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        var title: String
        var step: String
        var needsYou: Bool
        var count: Int
    }
    var macName: String
}
#endif
