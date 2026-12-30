// Black and white. The cyan ring is the logo and the only colour. Floating controls use iOS 26 Liquid Glass.
import SwiftUI

enum Jv {
    static let cyan = Color(red: 0.133, green: 0.827, blue: 0.933)    // #22d3ee
    static let ink = Color(red: 0.067, green: 0.067, blue: 0.067)      // #111111: text, links, buttons, bubbles
    static let amber = ink                                              // "needs you" and errors: black too
    static let secondary = Color(red: 0.431, green: 0.431, blue: 0.451) // #6e6e73
    static let bg = Color(red: 0.949, green: 0.949, blue: 0.969)       // #f2f2f7, iOS grouped background
    static let card = Color.white

    /// Inline markdown (bold, links) as styled text; falls back to the plain string.
    /// Cached, so a chat that redraws doesn't parse every answer again.
    @MainActor static func markdown(_ s: String) -> AttributedString {
        if let hit = markdownCache[s] { return hit }
        let parsed = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
        if markdownCache.count > 300 { markdownCache.removeAll() }
        markdownCache[s] = parsed
        return parsed
    }

    @MainActor private static var markdownCache: [String: AttributedString] = [:]

    static func money(_ v: Double) -> String {
        v < 0.01 && v > 0 ? "<$0.01" : String(format: "$%.2f", v)
    }

    static let time: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        return f
    }()

    @MainActor static func relative(_ d: Date?) -> String {
        guard let d else { return "never" }
        return relativeFormatter.localizedString(for: d, relativeTo: Date())
    }

    /// Made once: building a formatter for every row slowed long lists.
    @MainActor private static let relativeFormatter = RelativeDateTimeFormatter()
}

/// The Jarvis ring: still and glowing at rest, spinning while working, breathing while waiting for you.
struct JarvisRing: View {
    enum Mode { case idle, working, waiting }
    var mode: Mode = .idle
    var size: CGFloat = 22
    @State private var spin = false
    @State private var breathe = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let line = max(2, size * 0.14)
        let tint = Jv.cyan
        ZStack {
            Circle().strokeBorder(tint.opacity(mode == .working ? 0.25 : 1), lineWidth: line)
            if mode == .working {
                Circle()
                    .trim(from: 0, to: 0.7)
                    .stroke(tint, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .padding(line / 2)
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    // Scoped to the ring, so the endless spin never leaks into the layout around it.
                    .animation(spin ? .linear(duration: 1).repeatForever(autoreverses: false) : nil, value: spin)
            }
        }
        .frame(width: size, height: size)
        .scaleEffect(breathe ? 1.1 : 1)
        .animation(breathe ? .easeInOut(duration: 1.6).repeatForever() : .default, value: breathe)
        .onAppear { animate() }
        .onChange(of: mode) { _, _ in animate() }
        .accessibilityLabel(mode == .working ? "\(Brand.name) is working" : mode == .waiting ? "\(Brand.name) is waiting for you" : "\(Brand.name)")
    }

    /// Only a working ring spins and only a waiting ring breathes; a ring at rest runs no animation at all.
    private func animate() {
        spin = !reduceMotion && mode == .working
        breathe = !reduceMotion && mode == .waiting
    }
}

/// Liquid Glass for floating controls (the message box, banners). iOS 26 draws real glass;
/// older iOS, and builds without the iOS 26 SDK, get a frosted material.
struct Glass: ViewModifier {
    var radius: CGFloat = 22
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content.background(.regularMaterial, in: shape).shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        }
        #else
        content.background(.regularMaterial, in: shape).shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        #endif
    }
}

/// A plain white card for content. Apple keeps glass for the controls layer, not for content.
struct Card: ViewModifier {
    var radius: CGFloat = 18
    func body(content: Content) -> some View {
        content.background(Jv.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

extension View {
    func glass(_ radius: CGFloat = 22) -> some View { modifier(Glass(radius: radius)) }
    func card(_ radius: CGFloat = 18) -> some View { modifier(Card(radius: radius)) }
}

/// The grouped grey behind every screen, so white cards stand out without borders.
struct Backdrop: View {
    var body: some View {
        Jv.bg.ignoresSafeArea()
    }
}

struct CardLabel: View {
    let text: String
    var trailing: String?
    var body: some View {
        HStack {
            Text(text).font(.footnote).foregroundStyle(.secondary)
            Spacer()
            if let trailing { Text(trailing).font(.system(size: 12)).foregroundStyle(.secondary) }
        }
    }
}

struct ErrorBanner: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "wifi.exclamationmark")
            .font(.callout)
            .foregroundStyle(Jv.amber)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .glass(14)
    }
}

/// The Mac is away: what's shown was saved on this iPhone at `saved`.
struct OfflineBanner: View {
    let saved: Date?
    var body: some View {
        Label(text, systemImage: "icloud.slash")
            .font(.footnote)
            .foregroundStyle(Jv.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .glass(14)
            .accessibilityLabel(text)
    }

    private var text: String {
        guard let saved else { return "Offline, showing saved data" }
        let when = Calendar.current.isDateInToday(saved) ? saved.formatted(date: .omitted, time: .shortened)
            : saved.formatted(.dateTime.month(.abbreviated).day().hour().minute())
        return "Offline, showing saved data from \(when)"
    }
}

/// A list section header in sentence case. Give its Section .headerProminence(.increased):
/// iOS uppercases standard headers and ignores .textCase(nil) there.
struct SectionHeader: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(.secondary)
    }
}
