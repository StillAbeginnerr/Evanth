// The answer card's pieces: Jarvis's working steps folded into one line, a shimmer on the live step,
// sources as chips, and a light that travels the card's edge while Jarvis works.
import SwiftUI

/// What the card shows, in order: a run of thinking and step lines becomes one process group.
enum CardSegment: Identifiable {
    case item(ChatItem)
    case process([ChatItem])
    case sources([String], UUID)

    var id: UUID {
        switch self {
        case .item(let i): return i.id
        case .process(let items): return items[0].id
        case .sources(_, let id): return id
        }
    }

    static func build(_ items: [ChatItem]) -> [CardSegment] {
        var out: [CardSegment] = []
        var run: [ChatItem] = []
        var hosts: [String] = []
        var hostsID: UUID?
        func flush() {
            if !run.isEmpty { out.append(.process(run)); run = [] }
            if let id = hostsID, !hosts.isEmpty { out.append(.sources(hosts, id)); hosts = []; hostsID = nil }
        }
        for item in items {
            switch item.role {
            case .thinking:
                run.append(item)
            case .activity where item.text.hasPrefix("Sources: "):
                let list = item.text.dropFirst("Sources: ".count).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                for h in list where !hosts.contains(h) { hosts.append(h) }
                if hostsID == nil { hostsID = item.id }
            case .activity:
                run.append(item)
            default:
                // Sources belong under the answer they support.
                if item.role == .assistant {
                    if !run.isEmpty { out.append(.process(run)); run = [] }
                    out.append(.item(item))
                    if let id = hostsID, !hosts.isEmpty { out.append(.sources(hosts, id)); hosts = []; hostsID = nil }
                } else {
                    flush()
                    out.append(.item(item))
                }
            }
        }
        flush()
        return out
    }
}

/// Thinking and steps, folded into one line. Live: the current step, shimmering. Done: a count, click to open.
struct ProcessGroup: View {
    let items: [ChatItem]
    let live: Bool
    @State private var open = false
    @AppStorage("showThinking") private var showThinking = true

    private var visible: [ChatItem] { showThinking ? items : items.filter { $0.role != .thinking } }
    private var steps: Int { items.filter { $0.role == .activity }.count }

    private var headline: String {
        if live, let last = items.last {
            if last.role == .thinking { return "Thinking" }
            return clean(last.text)
        }
        if steps == 0 { return "Thought it through" }
        return "Worked through \(steps) step\(steps == 1 ? "" : "s")"
    }

    var body: some View {
        if visible.isEmpty { EmptyView() } else {
            VStack(alignment: .leading, spacing: 10) {
                Button { open.toggle() } label: {
                    HStack(spacing: 8) {
                        Group {
                            if live { JarvisRing(mode: .working, size: 12) }
                            else { Image(systemName: "sparkle").font(.system(size: 10, weight: .semibold)).foregroundStyle(Jv.cyan) }
                        }
                        .frame(width: 14, height: 14)
                        Text(headline)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .shimmer(live)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(open ? 90 : 0))
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(open ? "Hide steps" : "Show what \(Brand.name) did")

                if open {
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(visible) { item in
                            if item.role == .thinking {
                                Text(item.text)
                                    .font(.system(size: 12))
                                    .lineSpacing(3)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                StepRow(text: item.text)
                            }
                        }
                    }
                    .padding(.leading, 14)
                    .overlay(alignment: .leading) {
                        Rectangle().fill(LinearGradient(colors: [Jv.cyan.opacity(0.5), Color.primary.opacity(0.08)],
                                                        startPoint: .top, endPoint: .bottom))
                            .frame(width: 1)
                    }
                    .padding(.leading, 6)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .animation(.easeOut(duration: 0.18), value: open)
        }
    }

    private func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "`", with: "")
        if let first = t.unicodeScalars.first, first.properties.isEmojiPresentation || "⌨︎✓⏳🌐🧠🗑📏🧑‍💻🎯⌘🔔☑︎📅🔎⏹".unicodeScalars.contains(first) {
            t = String(t.drop(while: { !$0.isLetter }))
        }
        return t
    }
}

/// Web sources as small chips under the answer.
struct SourceChips: View {
    let hosts: [String]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(hosts.enumerated()), id: \.offset) { i, host in
                Button {
                    if let url = URL(string: "https://\(host)") { NSWorkspace.shared.open(url) }
                } label: {
                    HStack(spacing: 5) {
                        Text("\(i + 1)")
                            .font(.system(size: 9.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Jv.cyan)
                            .frame(width: 14, height: 14)
                            .background(Circle().fill(Jv.cyan.opacity(0.14)))
                        Text(host.replacingOccurrences(of: "www.", with: ""))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.leading, 4)
                    .padding(.trailing, 9)
                    .frame(height: 22)
                    .background(Capsule().fill(ControlFill(dark: scheme == .dark).rest))
                    .overlay(Capsule().strokeBorder(ControlFill(dark: scheme == .dark).stroke, lineWidth: 1))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Open \(host)")
            }
        }
    }
}

// MARK: - Motion

/// A soft band of light moving across text: the live step is happening now.
struct Shimmer: ViewModifier {
    let on: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if on && !reduceMotion {
            TimelineView(.animation) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
                content.overlay {
                    GeometryReader { g in
                        LinearGradient(colors: [.clear, Color.white.opacity(0.85), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: max(60, g.size.width * 0.35))
                            .offset(x: -g.size.width * 0.35 + CGFloat(t) * g.size.width * 1.7)
                    }
                    .mask(content)
                    .blendMode(.plusLighter)
                    .allowsHitTesting(false)
                }
            }
        } else {
            content
        }
    }
}

extension View {
    func shimmer(_ on: Bool) -> some View { modifier(Shimmer(on: on)) }
}

/// While Jarvis works, a cyan light travels around the card's edge.
struct WorkingEdge<S: InsettableShape>: View {
    let shape: S
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if active {
            TimelineView(.animation(paused: reduceMotion)) { ctx in
                let angle = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.6) / 2.6 * 360
                let gradient = AngularGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: Jv.cyan.opacity(0.0), location: 0.55),
                        .init(color: Jv.cyan.opacity(0.9), location: 0.78),
                        .init(color: Color.white.opacity(0.9), location: 0.8),
                        .init(color: Jv.cyan.opacity(0.0), location: 0.95),
                        .init(color: .clear, location: 1),
                    ],
                    center: .center, angle: .degrees(angle))
                ZStack {
                    shape.strokeBorder(gradient, lineWidth: 1.5)
                    shape.strokeBorder(gradient, lineWidth: 4).blur(radius: 6).opacity(0.6)
                }
            }
            .allowsHitTesting(false)
            .transition(.opacity)
        }
    }
}
