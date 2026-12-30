// The Today tab: a masthead with the date, a greeting and a one-line summary, how many steps wait for your OK,
// then three short plain-language paragraphs built on the Mac: Yesterday, Today and Achieved.
// The Daily report button shares the Mac's report text (the same text "Daily report (copy)" puts on the Mac clipboard).
// Read-only: it only fetches from the Mac. A daily local notification at the chosen time (default 08:00) opens this tab.
import SwiftUI
import UserNotifications

struct TodayView: View {
    @Environment(AppModel.self) private var app
    @State private var briefing: Briefing?
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Masthead(date: briefing?.date ?? Date(),
                             headline: briefing.map { $0.greeting ?? $0.headline },
                             summary: briefing?.summary)
                    WaitingCard(count: app.status?.nowItems.filter(\.needsYou).count ?? 0) { app.selectedTab = .mac }
                    if error != nil && briefing != nil {
                        OfflineBanner(saved: app.savedDate(OfflineCache.briefing))
                    } else if let error { ErrorBanner(text: error) }
                    if let b = briefing {
                        ForEach(b.sections) { BriefingCard(section: $0) }
                        // The Daily report: the same briefing as plain text in the share sheet. Nothing is sent unless you pick a target.
                        ShareLink(item: b.report, subject: Text("Daily report")) {
                            Label("Share daily report", systemImage: "square.and.arrow.up")
                                .font(.callout.weight(.semibold))
                                .frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent).tint(Jv.ink).foregroundStyle(.white)
                    } else if loading {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    }
                    BriefingTimeCard()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Today")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await load() }
            .task { await load() }
        }
    }

    private func load() async {
        if briefing == nil { briefing = app.savedBriefing() }   // shown at once; the Mac's copy replaces it
        guard let client = app.client else { return }
        loading = true
        defer { loading = false }
        do {
            briefing = try await client.briefing()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// How many steps wait for your OK. Tapping it opens the Mac tab, where you approve or stop them.
private struct WaitingCard: View {
    let count: Int
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                Image(systemName: count > 0 ? "hand.raised.fill" : "checkmark.circle")
                    .foregroundStyle(count > 0 ? Jv.ink : .secondary)
                Text(count == 0 ? "Nothing waiting for you" : count == 1 ? "1 thing waiting for your OK" : "\(count) things waiting for your OK")
                    .foregroundStyle(.primary)
                Spacer(minLength: 0)
                if count > 0 { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(count == 0)
        .accessibilityHint(count > 0 ? "Opens the Mac tab to approve or stop" : "")
    }
}

/// The date in small capitals beside the ring, a serif greeting, the one-line summary and a hairline rule.
private struct Masthead: View {
    let date: Date
    let headline: String?
    let summary: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                JarvisRing(size: 14)
                Text(date.formatted(.dateTime.weekday(.wide).day().month(.wide).year()).uppercased())
                    .font(.caption.weight(.semibold))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(headline ?? "Your briefing")
                .font(.system(.title2, design: .serif).weight(.bold))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            if let summary {
                Text(summary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Rectangle().fill(.primary.opacity(0.85)).frame(height: 1)
        }
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
    }
}

/// One section: a serif headline, a one-line summary (which is also the empty state, e.g. "Nothing due today."),
/// then the items with times in a fixed column on the left. Text wraps instead of truncating.
private struct BriefingCard: View {
    let section: Briefing.Section
    @ScaledMetric(relativeTo: .subheadline) private var timeWidth: CGFloat = 84
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(section.title)
                    .font(.system(.headline, design: .serif).weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                // With no rows the summary is the whole paragraph, so it reads as body text.
                Text(section.summary)
                    .font(section.rows.isEmpty ? .body : .subheadline)
                    .foregroundStyle(section.rows.isEmpty ? .primary : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if !section.rows.isEmpty {
                Divider()
                ForEach(section.rows) { r in
                    let layout = typeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
                    layout {
                        Text(r.time)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                            .frame(width: typeSize.isAccessibilitySize ? nil : timeWidth, alignment: .leading)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(r.title).font(.body)
                                .fixedSize(horizontal: false, vertical: true)
                            if let d = r.detail, !d.isEmpty {
                                Text(d).font(.footnote).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// When the daily notification arrives.
private struct BriefingTimeCard: View {
    @State private var on = BriefingSchedule.on
    @State private var time = BriefingSchedule.time

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Daily briefing", isOn: $on).tint(Jv.ink)
            if on { DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute) }
        }
        .padding(16)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onChange(of: on) { _, v in BriefingSchedule.on = v; BriefingSchedule.apply() }
        .onChange(of: time) { _, v in BriefingSchedule.time = v; BriefingSchedule.apply() }
    }
}

/// A repeating local notification at the chosen time that opens the briefing. Default on, 08:00.
enum BriefingSchedule {
    private static let id = "morning-briefing", onKey = "briefingOn", minutesKey = "briefingMinutes"

    static var on: Bool {
        get { UserDefaults.standard.object(forKey: onKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: onKey) }
    }

    static var minutes: Int { UserDefaults.standard.object(forKey: minutesKey) as? Int ?? 8 * 60 }

    static var time: Date {
        get { Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(minutes) * 60) }
        set {
            let c = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            UserDefaults.standard.set((c.hour ?? 8) * 60 + (c.minute ?? 0), forKey: minutesKey)
        }
    }

    /// Replaces any earlier schedule (same id), so it's safe to call at every launch.
    static func apply() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard on else { return }
        let c = UNMutableNotificationContent()
        c.title = "Your Morning Briefing"
        c.body = "Yesterday, today's plan and what you got done."
        c.sound = .default
        c.userInfo = ["url": "jarvis://briefing"]
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: minutes / 60, minute: minutes % 60), repeats: true)
        center.add(UNNotificationRequest(identifier: id, content: c, trigger: trigger))
    }
}
