// Unit tests: pairing-link parsing, decoding the Mac's JSON (old and new Macs), unique ids, and request signing.
import UserNotifications
import XCTest
@testable import Jarvis

final class PairingTests: XCTestCase {
    func testParsesNewLinkWithTLSAndFingerprint() throws {
        let fp = String(repeating: "ab", count: 32)
        let p = try XCTUnwrap(Pairing(link: "jarvis://pair?host=MacBook-Air.local&port=51789&token=secret&tls=51790&fp=\(fp.uppercased())"))
        XCTAssertEqual(p.host, "MacBook-Air.local")
        XCTAssertEqual(p.port, 51789)
        XCTAssertEqual(p.token, "secret")
        XCTAssertEqual(p.tlsPort, 51790)
        XCTAssertEqual(p.fingerprint, fp, "fingerprints are kept lowercase")
        XCTAssertTrue(p.usesTLS)
        XCTAssertEqual(p.baseURL?.absoluteString, "https://MacBook-Air.local:51790")
    }

    func testParsesOldLinkAsPlainConnection() throws {
        let p = try XCTUnwrap(Pairing(link: "jarvis://pair?host=MacBook-Air&token=secret"))
        XCTAssertEqual(p.host, "MacBook-Air.local", "a bare name gets .local")
        XCTAssertEqual(p.port, Pairing.defaultPort)
        XCTAssertNil(p.tlsPort)
        XCTAssertFalse(p.usesTLS)
        XCTAssertEqual(p.baseURL?.absoluteString, "http://MacBook-Air.local:51789")
    }

    func testRejectsBadLinks() {
        XCTAssertNil(Pairing(link: "https://pair?host=a&token=b"), "wrong scheme")
        XCTAssertNil(Pairing(link: "jarvis://other?host=a&token=b"), "wrong host")
        XCTAssertNil(Pairing(link: "jarvis://pair?host=a"), "no token")
        XCTAssertNil(Pairing(link: "jarvis://pair?token=b"), "no host")
    }

    func testIgnoresMalformedFingerprint() throws {
        let p = try XCTUnwrap(Pairing(link: "jarvis://pair?host=a.local&token=b&tls=51790&fp=xyz"))
        XCTAssertNil(p.fingerprint)
        XCTAssertEqual(p.tlsPort, 51790)
    }

    func testAddressesKeptAsTheyAre() {
        XCTAssertEqual(Pairing.normalize("100.101.102.103"), "100.101.102.103")
        XCTAssertEqual(Pairing.normalize(" mac.local "), "mac.local")
        let v6 = Pairing(host: "fd00::1", port: 51789, token: "t")
        XCTAssertEqual(v6.baseURL?.absoluteString, "http://[fd00::1]:51789")
    }
}

final class DecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ json: String, as: T.Type = T.self) throws -> T {
        try JarvisClient.decoder.decode(T.self, from: Data(json.utf8))
    }

    func testOldMacStatusWithoutNewFields() throws {
        let s: MacStatus = try decode("""
        {"name":"Mac","busy":false,"routinesRunning":0,"allowUntil":null,"today":0.1,"month":1.5,"budget":5,"screenAllowed":true}
        """)
        XCTAssertNil(s.battery)
        XCTAssertNil(s.now)
        XCTAssertTrue(s.nowItems.isEmpty)
        XCTAssertNil(s.questionsToday)
    }

    func testNewMacStatusWithBatteryNowAndApproval() throws {
        let s: MacStatus = try decode("""
        {"name":"Mac","busy":true,"routinesRunning":1,"allowUntil":"2026-12-11T10:00:00Z","today":0.2,"month":1,"budget":5,
         "screenAllowed":true,"questionsToday":12,"routineRunsToday":2,
         "battery":{"percent":81,"onBattery":true,"charging":false,"minutesLeft":156},
         "now":[{"id":"task-1","kind":"task","title":"Compare CRMs","step":"Searching","needsYou":false},
                {"id":"main","kind":"chat","title":"Reply to Sam","step":"Waiting for you","needsYou":true,
                 "approval":{"itemId":"A1","text":"Click Send in Mail","risky":true,"canGrant":true,"detail":"Hi Sam"}}]}
        """)
        XCTAssertEqual(s.battery?.percent, 81)
        XCTAssertEqual(s.battery?.minutesLeft, 156)
        XCTAssertNotNil(s.allowUntil)
        XCTAssertEqual(s.nowItems.count, 2)
        let chat = try XCTUnwrap(s.nowItems.first { $0.kind == "chat" })
        XCTAssertEqual(chat.id, "main")
        XCTAssertTrue(chat.actionable)
        XCTAssertEqual(chat.approval?.itemId, "A1")
        XCTAssertEqual(chat.approval?.canGrant, true)
    }

    func testDuplicateTitlesFromOlderMacGetUniqueIDs() throws {
        let s: MacStatus = try decode("""
        {"name":"Mac","busy":true,"routinesRunning":0,"today":0,"month":0,"budget":5,"screenAllowed":false,
         "now":[{"kind":"task","title":"Research","step":"a","needsYou":false},
                {"kind":"task","title":"Research","step":"b","needsYou":false},
                {"kind":"task","title":"Research","step":"c","needsYou":false}]}
        """)
        let ids = s.nowItems.map(\.id)
        XCTAssertEqual(Set(ids).count, 3, "ids must be unique: \(ids)")
        XCTAssertFalse(s.nowItems[0].actionable, "older Macs send no id, so nothing to act on")
    }

    func testChatItemUnknownRoleBecomesActivity() throws {
        let item: ChatItem = try decode("""
        {"id":"1","role":"somethingNew","text":"x","risky":false,"status":"pending","canGrant":false,"rating":0}
        """)
        XCTAssertEqual(item.role, .activity)
    }

    func testFractionalSecondDates() throws {
        let run: RoutineRun = try decode("""
        {"id":"r","name":"GRE","finished":"2026-12-11T08:10:00.123Z","result":"ok","needsAttention":false,"cost":0.01}
        """)
        XCTAssertNotNil(run.finished)
    }

    func testBriefingDecodesISODateAndParagraphSections() throws {
        let b: Briefing = try decode("""
        {"date":"2026-12-11T08:00:00Z","greeting":"Good morning","summary":"You have one event today.",
         "headline":"Good morning. You have one event today.",
         "sections":[{"title":"Yesterday","summary":"Yesterday was quiet.","rows":[]},
                     {"title":"Today","summary":"Your calendar is clear today.","rows":[]},
                     {"title":"Achieved","summary":"Today is a fresh start.","rows":[]}],
         "report":"Daily report · Friday 11 December 2026","calendarAllowed":true,"remindersAllowed":true}
        """)
        XCTAssertEqual(b.date, ISO8601DateFormatter().date(from: "2026-12-11T08:00:00Z"))
        XCTAssertEqual(b.sections.map(\.title), ["Yesterday", "Today", "Achieved"])
        XCTAssertTrue(b.report.hasPrefix("Daily report"))
    }

    func testSnapshotSummarisesStatus() throws {
        let s: MacStatus = try decode("""
        {"name":"Mac","busy":false,"routinesRunning":0,"today":0.18,"month":1,"budget":5,"screenAllowed":true,
         "battery":{"percent":50,"onBattery":false,"charging":true},
         "now":[{"id":"routine-x","kind":"routine","title":"Lead finder","step":"Searching","needsYou":true}]}
        """)
        let snap = JarvisSnapshot(status: s)
        XCTAssertEqual(snap.headline, "Needs you")
        XCTAssertEqual(snap.needsYou, 1)
        XCTAssertEqual(snap.battery, 50)
        XCTAssertTrue(snap.charging)
        XCTAssertEqual(snap.nowTitle, "Lead finder")
    }
}

final class SigningTests: XCTestCase {
    /// Reference value computed independently with Python's hmac and hashlib.
    func testSignatureMatchesReference() {
        let sig = Signing.signature(token: "abc123", method: "post", target: "/api/chat", time: "1700000000",
                                    nonce: "nonce-12345", body: Data(#"{"text":"hi"}"#.utf8))
        XCTAssertEqual(sig, "df9a5681c16f44c46b774402a97eee03b4bdaedf0701c1a2dd32c2517a886949")
    }

    func testHeadersCarrySignatureNotToken() {
        let h = Signing.headers(token: "abc123", method: "GET", target: "/api/status", body: Data(),
                                now: Date(timeIntervalSince1970: 1_700_000_000), nonce: "n-1234567")
        XCTAssertEqual(h["X-Jarvis-Time"], "1700000000")
        XCTAssertEqual(h["X-Jarvis-Nonce"], "n-1234567")
        XCTAssertEqual(h["X-Jarvis-Signature"]?.count, 64)
        XCTAssertFalse(h.values.contains("abc123"), "the access code itself must never be sent")
    }

    func testFingerprintOfEmptyData() {
        XCTAssertEqual(Signing.fingerprint(Data()), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }
}

final class NotificationTests: XCTestCase {
    private let feedJSON = """
    {"latest":300,"events":[
      {"seq":100,"kind":"task","title":"Compare CRMs","status":"done","summary":"A table of three tools.","finished":"2026-12-11T09:00:00Z"},
      {"seq":200,"kind":"routine","title":"Lead finder","status":"needsYou","summary":"3 leads, one needs a reply."},
      {"seq":300,"kind":"phone","title":"Reply to Sam","status":"stopped","summary":""}]}
    """

    private var feed: EventsFeed { get throws { try JarvisClient.decoder.decode(EventsFeed.self, from: Data(feedJSON.utf8)) } }

    func testDecodesFeed() throws {
        let f = try feed
        XCTAssertEqual(f.latest, 300)
        XCTAssertEqual(f.events.map(\.seq), [100, 200, 300])
        XCTAssertNotNil(f.events[0].finished)
        XCTAssertNil(f.events[1].finished)
    }

    func testFirstCheckOnlySetsCursor() throws {
        let (notify, cursor) = Notifier.newCompletions(try feed, cursor: nil)
        XCTAssertTrue(notify.isEmpty, "a fresh install must not announce old work")
        XCTAssertEqual(cursor, 300)
    }

    func testOnlyNewCompletionsInOrder() throws {
        let (notify, cursor) = Notifier.newCompletions(try feed, cursor: 150)
        XCTAssertEqual(notify.map(\.seq), [200, 300])
        XCTAssertEqual(cursor, 300)
        XCTAssertTrue(Notifier.newCompletions(try feed, cursor: 300).notify.isEmpty, "nothing twice")
    }

    func testCursorNeverMovesBack() {
        let empty = EventsFeed(latest: 0, events: [])   // e.g. the Mac restarted and its feed is empty
        XCTAssertEqual(Notifier.newCompletions(empty, cursor: 500).cursor, 500)
    }

    func testNotificationWording() throws {
        let e = try feed.events
        let done = Notifier.content(for: e[0])
        XCTAssertEqual(done.title, "Task done: Compare CRMs")
        XCTAssertEqual(done.body, "A table of three tools.")
        XCTAssertEqual(done.threadIdentifier, "completions")
        XCTAssertEqual(done.userInfo["url"] as? String, "jarvis://status")

        let routine = Notifier.content(for: e[1])
        XCTAssertEqual(routine.title, "Lead finder needs you")
        XCTAssertEqual(routine.userInfo["url"] as? String, "jarvis://routines")

        let stopped = Notifier.content(for: e[2])
        XCTAssertEqual(stopped.title, "Chat stopped: Reply to Sam")
        XCTAssertEqual(stopped.body, "Open \(Brand.name) to see it.", "an empty summary still says something useful")
    }

    /// The notification is accepted by the system's notification center (scheduled, then removed).
    func testNotificationCanBeScheduled() async throws {
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        try XCTSkipUnless(status == .authorized || status == .provisional,
                          "Notifications are off for \(Brand.name) on this device; allow them in Settings → Notifications → \(Brand.name) to run this test.")
        let id = "jarvis-test-\(UUID().uuidString)"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3600, repeats: false)
        try await center.add(UNNotificationRequest(identifier: id, content: Notifier.content(for: try feed.events[0]), trigger: trigger))
        let pending = await center.pendingNotificationRequests()
        XCTAssertTrue(pending.contains { $0.identifier == id })
        center.removePendingNotificationRequests(withIdentifiers: [id])
    }
}
