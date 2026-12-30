// History kept on the phone: shown straight away at launch, readable when the Mac is away, merged when it answers.
import Foundation
import Observation

@MainActor @Observable
final class HistoryStore {
    private(set) var items: [HistoryItem]
    /// The last fetch failed, so `items` is what was saved on this iPhone.
    private(set) var offline = false
    /// Why the last fetch failed, for when nothing is saved yet.
    private(set) var error: String?
    private(set) var loading = false

    /// At most this many entries are kept on the phone, newest first.
    nonisolated static let limit = 500

    init() { items = Self.read() }

    /// Fetches from the Mac in the background, merges into what's saved, and saves the result.
    func refresh(_ client: JarvisClient?) async {
        guard let client, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let fresh = try await client.history()
            let merged = Self.merge(saved: items, fresh: fresh)
            if merged != items { items = merged; Self.write(merged) }
            offline = false
            error = nil
        } catch JarvisError.notFound {
            offline = true
            error = "Update \(Brand.name) on your Mac to see this."
        } catch {
            offline = true
            self.error = "Couldn't load. \(error.localizedDescription)"
        }
    }

    /// Unpairing forgets the old Mac's history.
    func clear() {
        items = []
        offline = false
        error = nil
        let url = Self.url
        Task.detached { try? FileManager.default.removeItem(at: url) }
    }

    /// The Mac's copy wins for anything it still has; older entries it no longer sends stay. Newest first.
    nonisolated static func merge(saved: [HistoryItem], fresh: [HistoryItem], limit: Int = limit) -> [HistoryItem] {
        let freshIDs = Set(fresh.map(\.id))
        let all = fresh + saved.filter { !freshIDs.contains($0.id) }
        let sorted = all.enumerated().sorted { a, b in
            let da = a.element.date ?? .distantPast, db = b.element.date ?? .distantPast
            return da != db ? da > db : a.offset < b.offset
        }
        return Array(sorted.map(\.element).prefix(limit))
    }

    // MARK: Disk

    private nonisolated static var url: URL {
        URL.documentsDirectory.appending(path: "history.json")
    }

    private nonisolated static func read() -> [HistoryItem] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([HistoryItem].self, from: data)) ?? []
    }

    private nonisolated static func write(_ items: [HistoryItem]) {
        let url = url
        Task.detached(priority: .utility) {
            guard let data = try? JSONEncoder().encode(items) else { return }
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}
