// Small text helpers used everywhere: trimming, clipping to a length, and money.
import Foundation

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Trimmed, lowercased, runs of whitespace collapsed to one space: for spotting duplicate memories and rules.
    var dedupKey: String { lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    func clipped(_ n: Int) -> String { count > n ? String(prefix(n - 1)) + "…" : self }
}

func money(_ v: Double) -> String { v < 0.01 ? String(format: "$%.4f", v) : String(format: "$%.2f", v) }
