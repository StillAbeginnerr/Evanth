// Jarvis for iPhone: chat with Jarvis on your Mac, approve its serious steps with Face ID,
// read today's briefing, run routines, work through leads and watch the Mac's screen.
import SwiftUI
import UserNotifications

@main
struct JarvisApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var app = AppModel()
    @State private var intro = true
    @Environment(\.scenePhase) private var phase

    init() { BackgroundRefresh.register() }

    var body: some Scene {
        WindowGroup {
            ZStack {
                if app.pairing == nil {
                    PairView()
                } else {
                    RootTabs()
                }
                // Above the tabs with a fixed zIndex, so the fade-out runs to the end instead of being cut.
                if intro {
                    IntroView(paired: app.pairing != nil, host: app.pairing?.host)
                        .zIndex(1)
                        .transition(.opacity)
                }
            }
            // The launch screen's colour under everything, so no white frame shows before the intro draws.
            .background(Jv.bg.ignoresSafeArea())
            .task { await finishIntro() }
            .environment(app)
            .preferredColorScheme(.light)
            .tint(Jv.ink)
            .onOpenURL { app.open($0) }
            .onReceive(NotificationCenter.default.publisher(for: .jarvisOpenURL)) { note in
                if let url = note.object as? URL { app.open(url) }
            }
            .onChange(of: phase, initial: true) { _, p in
                switch p {
                case .active:
                    app.becameActive()
                    UNUserNotificationCenter.current().setBadgeCount(0)
                case .background:
                    app.stopStatusLoop()
                    BackgroundRefresh.schedule()
                default: break
                }
            }
        }
    }

    /// A short hand-off from the launch screen, then the tabs. It never waits for the Mac: the tabs show saved
    /// history at once and fill in as the Mac answers in the background.
    /// Long enough to read the name, then one gentle fade (a plain cut with Reduce Motion).
    @MainActor private func finishIntro() async {
        try? await Task.sleep(for: .milliseconds(700))
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.45)) { intro = false }
    }
}

/// The first screen: the cyan ring in the same spot as the launch screen, so launch flows straight into it,
/// with the name above, a soft glow behind, and a quiet "Loading" line with a spinner (plus the paired Mac's address) underneath.
/// Everything is drawn in full from the first frame: nothing fades in, so there is no half-drawn state.
private struct IntroView: View {
    let paired: Bool
    var host: String?

    var body: some View {
        ZStack {
            Jv.bg
            RadialGradient(colors: [Jv.cyan.opacity(0.18), Jv.cyan.opacity(0)], center: .center,
                           startRadius: 0, endRadius: 140)
                .frame(width: 280, height: 280)
            Circle()
                .strokeBorder(Jv.secondary.opacity(0.15), lineWidth: 1)
                .frame(width: 96, height: 96)
            JarvisRing(mode: paired ? .working : .idle, size: 64)
                .overlay(alignment: .bottom) {
                    Text(Brand.name)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Jv.ink)
                        .fixedSize()
                        .offset(y: -96)
                }
                .overlay(alignment: .top) {
                    status.offset(y: 96)
                }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    private var status: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Loading")
                    .font(.subheadline)
                    .foregroundStyle(Jv.secondary)
            }
            if let host, !host.isEmpty {
                Text(host)
                    .font(.footnote)
                    .foregroundStyle(Jv.secondary.opacity(0.8))
                    .lineLimit(1)
            }
        }
        .fixedSize()
    }

    private var label: String {
        guard let host, !host.isEmpty else { return "\(Brand.name), loading" }
        return "\(Brand.name), loading, \(host)"
    }
}

/// Opens the Mac tab when a "Jarvis needs you" notification is tapped, and shows them while the app is open.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Notifier.requestPermission()   // first launch: iOS asks once and remembers the answer
        BriefingSchedule.apply()
        return true
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let s = response.notification.request.content.userInfo["url"] as? String, let url = URL(string: s) else { return }
        await MainActor.run { NotificationCenter.default.post(name: .jarvisOpenURL, object: url) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound, .badge]
    }
}

extension Notification.Name {
    static let jarvisOpenURL = Notification.Name("jarvisOpenURL")
}

struct RootTabs: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        let waiting = app.status?.nowItems.filter(\.needsYou).count ?? 0
        TabView(selection: $app.selectedTab) {
            ChatView()
                .tabItem { Label("Chat", systemImage: "bubble.left.and.text.bubble.right") }
                .tag(AppModel.Tab.chat)
                .badge(app.chat.pendingApproval == nil ? 0 : 1)
            TodayView()
                .tabItem { Label("Today", systemImage: "sun.horizon") }
                .tag(AppModel.Tab.today)
            RoutinesView()
                .tabItem { Label("Routines", systemImage: "clock.arrow.2.circlepath") }
                .tag(AppModel.Tab.routines)
            MacView()
                .tabItem { Label("Mac", systemImage: "desktopcomputer") }
                .tag(AppModel.Tab.mac)
                .badge(waiting)
            DetailsView()
                .tabItem { Label("Details", systemImage: "list.bullet") }
                .tag(AppModel.Tab.details)
        }
    }
}
