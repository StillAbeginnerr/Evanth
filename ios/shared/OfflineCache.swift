// The offline copy: the Mac's last answers for status, Today, the chat list and each chat, kept as JSON on the phone.
import Foundation
import os

/// Saves the raw JSON of a few read-only routes after each successful fetch, so the app can show them while the Mac
/// is away. A failed request never touches it; only unpairing clears it.
enum OfflineCache {
    static let status = "/api/status", briefing = "/api/briefing", chats = "/api/chats"
    static func chat(_ id: String) -> String { "/api/chat/\(id)" }

    /// Keeps `data` for `path` if it's one of the saved routes. Skips the write when nothing changed (chats poll fast).
    static func keep(_ data: Data, for path: String) {
        guard isKept(path), let url = url(path) else { return }
        let changed = lastWrite.withLock { seen -> Bool in
            if seen[path] == data { return false }
            seen[path] = data
            return true
        }
        guard changed else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// The saved copy of `path` and when it was saved, or nil if there's none (or it no longer decodes).
    static func load<T: Decodable>(_ type: T.Type, _ path: String) -> (value: T, saved: Date)? {
        guard let url = url(path), let data = try? Data(contentsOf: url),
              let value = try? JarvisClient.decoder.decode(T.self, from: data) else { return nil }
        return (value, savedDate(path) ?? Date())
    }

    /// When `path` was last saved.
    static func savedDate(_ path: String) -> Date? {
        guard let url = url(path) else { return nil }
        return (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// Unpairing forgets the old Mac's data.
    static func clear() {
        lastWrite.withLock { $0 = [:] }
        try? FileManager.default.removeItem(at: folder)
    }

    // MARK: Files

    /// What was last written per route in this run, so an unchanged poll doesn't rewrite the file.
    private static let lastWrite = OSAllocatedUnfairLock(initialState: [String: Data]())

    private static var folder: URL { URL.applicationSupportDirectory.appending(path: "offline", directoryHint: .isDirectory) }

    private static func isKept(_ path: String) -> Bool {
        [status, briefing, chats].contains(path) || path.hasPrefix("/api/chat/") && path.split(separator: "/").count == 3
    }

    /// "/api/chat/<id>" → offline/api-chat-<id>.json. Only plain ids (letters, digits, dashes) make a file name.
    private static func url(_ path: String) -> URL? {
        let name = path.split(separator: "/").joined(separator: "-")
        guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return nil }
        return folder.appending(path: name + ".json")
    }
}
