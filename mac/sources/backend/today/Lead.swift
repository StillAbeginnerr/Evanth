// Lead finder: an early user found in a public post, with a drafted personal reply you send yourself.
import AppKit

struct Lead: Codable, Identifiable, Equatable {
    enum Status: String, Codable, CaseIterable {
        case new = "New", contacted = "Contacted", replied = "Replied", notFit = "Not a fit"
    }

    var id = UUID()
    var handle: String
    var platform: String
    var url: String
    var quote: String
    var why: String
    var fit: Int
    var message: String
    var postDate: String?
    var found = Date()
    var status = Status.new

    static func normalize(_ url: String) -> String {
        var s = url.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        for p in ["https://", "http://", "www.", "old.", "m."] where s.hasPrefix(p) { s.removeFirst(p.count) }
        if let q = s.firstIndex(of: "?") { s = String(s[..<q]) }
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }

    static let defaultProfile = """
    Describe your product and ideal users here.
    """
}
