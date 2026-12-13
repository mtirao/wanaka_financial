import SwiftUI
import PersonalFinancialKit

/// Spent so far (vs last month), daily average, top category.
struct MonthSummaryView: View {
    let stats: MonthStats
    let currency: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(stats.isCurrentMonth ? "Spent so far" : "Spent")
                    .font(.subheadline).foregroundStyle(.secondary)
                Text(stats.total.money(currency))
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                comparison
            }

            HStack(alignment: .top, spacing: 12) {
                tile("Daily average", stats.dailyAverage.money(currency),
                     "over \(stats.elapsedDays) \(stats.elapsedDays == 1 ? "day" : "days")")
                if let top = stats.topCategory {
                    Divider()
                    tile("Top category", top.category.label,
                         "\(top.total.money(currency)) · \(percent(top.total))")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder private var comparison: some View {
        let previousName = stats.month.adding(-1).shortName
        if let change = stats.change {
            // More spending is bad: up = red, down = green (arrow + sign carry the direction).
            let up = change > 0
            HStack(spacing: 6) {
                Label(change.formatted(.percent.precision(.fractionLength(0...1)).sign(strategy: .always(includingZero: false))),
                      systemImage: up ? "arrow.up.right" : change < 0 ? "arrow.down.right" : "minus")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .foregroundStyle(up ? Color.red : change < 0 ? Color.green : Color.secondary)
                    .background((up ? Color.red : change < 0 ? Color.green : Color.secondary).opacity(0.12), in: Capsule())
                Text(stats.isCurrentMonth ? "vs same days of \(previousName)" : "vs \(previousName)")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } else {
            Text("\(stats.expenses.count) \(stats.expenses.count == 1 ? "expense" : "expenses")")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func tile(_ title: String, _ value: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }

    private func percent(_ value: Decimal) -> String {
        guard stats.total > 0 else { return "0%" }
        let share = NSDecimalNumber(decimal: value / stats.total).doubleValue
        return "\(share.formatted(.percent.precision(.fractionLength(0)))) of spending"
    }
}
