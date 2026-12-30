// Usage and cost: recording each API call and adding it up for today and this month.
import Foundation

@MainActor
extension Store {
    func recordUsage(input: Int, output: Int, cacheRead: Int, cacheWrite: Int, searches: Int = 0) {
        let cost = (Double(input) + Double(cacheWrite) * 1.25 + Double(cacheRead) * 0.1) * priceIn / 1_000_000
            + Double(output) * priceOut / 1_000_000
            + Double(searches) * pricePerSearch
        usage.append(UsageRecord(date: Date(), input: input, output: output,
                                 cacheRead: cacheRead, cacheWrite: cacheWrite, cost: cost,
                                 searches: searches > 0 ? searches : nil))
    }

    func totals(since start: Date) -> UsageTotals {
        var t = UsageTotals()
        for r in usage where r.date >= start {
            t.requests += 1
            t.input += r.input + r.cacheRead + r.cacheWrite
            t.output += r.output
            t.cost += r.cost
        }
        return t
    }

    var monthCost: Double {
        let start = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        return totals(since: start).cost
    }
}
