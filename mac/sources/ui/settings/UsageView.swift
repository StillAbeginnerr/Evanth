// Usage: questions, tokens and cost today and this month, against the monthly budget.
import AppKit
import SwiftUI

struct UsageView: View {
    @ObservedObject var store = Store.shared

    var body: some View {
        let cal = Calendar.current
        let now = Date()
        let rows: [(String, UsageTotals)] = [
            ("Today", store.totals(since: cal.startOfDay(for: now))),
            ("This week", store.totals(since: cal.dateInterval(of: .weekOfYear, for: now)?.start ?? now)),
            ("This month", store.totals(since: cal.dateInterval(of: .month, for: now)?.start ?? now)),
            ("All time", store.totals(since: .distantPast)),
        ]
        return Form {
            Section("Usage") {
                Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                    GridRow {
                        Text("")
                        Text("Requests")
                        Text("Tokens in")
                        Text("Tokens out")
                        Text("Cost")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    ForEach(rows, id: \.0) { r in
                        GridRow {
                            Text(r.0)
                            Text("\(r.1.requests)")
                            Text(r.1.input.formatted())
                            Text(r.1.output.formatted())
                            Text(money(r.1.cost)).bold()
                        }
                    }
                }
            }
            Section("Monthly budget") {
                HStack {
                    Text("Warn me above")
                    TextField("", value: $store.monthlyBudget, format: .currency(code: "USD")).frame(width: 90)
                }
                if store.monthCost > store.monthlyBudget {
                    Text("Over budget this month.").foregroundStyle(.red)
                }
                Text("Estimated from Haiku 5.5 prices ($0.10 in / $0.50 out per million tokens). Your bill at console.anthropic.com is the source of truth.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
