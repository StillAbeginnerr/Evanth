// Jarvis widgets: the Mac at a glance on the Home Screen and Lock Screen, and the Live Activity
// (Lock Screen and Dynamic Island) while Jarvis works. Black and white; the cyan ring is the only colour.
// The data comes from the app (SharedStore.snapshot), which saves it whenever it checks the Mac.
import ActivityKit
import SwiftUI
import WidgetKit

private let cyan = Color(red: 0.133, green: 0.827, blue: 0.933)  // design-token: Jv.cyan; the widget target can't see Jv

@main
struct JarvisWidgetBundle: WidgetBundle {
    var body: some Widget {
        JarvisStatusWidget()
        JarvisLiveActivity()
    }
}

// MARK: - Status widget

struct StatusEntry: TimelineEntry {
    let date: Date
    let snapshot: JarvisSnapshot?
}

struct StatusProvider: TimelineProvider {
    func placeholder(in context: Context) -> StatusEntry { StatusEntry(date: Date(), snapshot: nil) }

    func getSnapshot(in context: Context, completion: @escaping (StatusEntry) -> Void) {
        completion(StatusEntry(date: Date(), snapshot: SharedStore.snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StatusEntry>) -> Void) {
        // The app asks for a redraw when something changes; this is only a fallback.
        let entry = StatusEntry(date: Date(), snapshot: SharedStore.snapshot)
        completion(Timeline(entries: [entry], policy: .after(Date(timeIntervalSinceNow: 30 * 60))))
    }
}

struct JarvisStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "JarvisStatus", provider: StatusProvider()) { entry in
            StatusWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(URL(string: "jarvis://status"))
        }
        .configurationDisplayName("\(Brand.name)")
        .description("What \(Brand.name) is doing on your Mac, and when it needs you.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

struct Ring: View {
    var size: CGFloat = 18
    var body: some View {
        Circle().strokeBorder(cyan, lineWidth: max(2, size * 0.16)).frame(width: size, height: size)
    }
}

struct StatusWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StatusEntry

    var body: some View {
        if let s = entry.snapshot {
            switch family {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 1) {
                        Image(systemName: s.needsYou > 0 ? "hand.raised.fill" : s.working ? "ellipsis" : "checkmark")
                        if let b = s.battery { Text("\(b)%").font(.caption2) }
                    }
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(Brand.name) · \(s.headline)").font(.headline).widgetAccentable()
                    Text(s.nowTitle ?? "Nothing running").lineLimit(1)
                    Text(s.updated, style: .relative).font(.caption2)
                }
            default:
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Ring()
                        Text(s.headline).font(.headline)
                        Spacer(minLength: 0)
                        if let b = s.battery {
                            Label("\(b)%", systemImage: s.charging ? "battery.100percent.bolt" : "battery.75percent")
                                .font(.caption.weight(.semibold)).labelStyle(.titleAndIcon)
                        }
                    }
                    if let title = s.nowTitle {
                        Text(title).font(.subheadline.weight(.medium)).lineLimit(2)
                        if let step = s.nowStep, family == .systemMedium {
                            Text(step).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    } else {
                        Text("Nothing running").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    HStack {
                        Text(s.macName).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(s.updated, style: .relative)
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Ring()
                Text("Open \(Brand.name) to connect to your Mac.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Live Activity

struct JarvisLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: JarvisActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Ring(size: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.state.needsYou ? "\(Brand.name) needs you" : "\(Brand.name) is working")
                        .font(.headline)
                    Text(context.state.title).font(.subheadline).lineLimit(1)
                    Text(context.state.step).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if context.state.count > 1 {
                    Text("+\(context.state.count - 1)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            .padding()
            .widgetURL(URL(string: "jarvis://status"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Ring(size: 24) }
                DynamicIslandExpandedRegion(.trailing) {
                    Image(systemName: context.state.needsYou ? "hand.raised.fill" : "ellipsis")
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(context.state.step).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Ring(size: 14)
            } compactTrailing: {
                Image(systemName: context.state.needsYou ? "hand.raised.fill" : "ellipsis")
            } minimal: {
                Ring(size: 14)
            }
            .widgetURL(URL(string: "jarvis://status"))
        }
    }
}
