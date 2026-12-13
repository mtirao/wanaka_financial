import Charts
import SwiftUI
import PersonalFinancialKit

/// One bar per day of the month; touch-and-drag shows that day's total.
/// The list below is the table view of the same data.
struct DailyChartView: View {
    let stats: MonthStats
    let currency: String
    @State private var selectedDay: Int?

    private struct Bar: Identifiable {
        let day: Int
        let value: Double
        var id: Int { day }
    }

    private var bars: [Bar] {
        (1...stats.month.dayCount).map { day in
            Bar(day: day, value: NSDecimalNumber(decimal: stats.byDay[stats.month.day(day)] ?? 0).doubleValue)
        }
    }

    var body: some View {
        Chart {
            ForEach(bars) { bar in
                // Automatic width: `.ratio` only applies to categorical axes and draws nothing here.
                BarMark(x: .value("Day", bar.day), y: .value("Spent", bar.value))
                    .foregroundStyle(Color.brand.opacity(selectedDay == nil || selectedDay == bar.day ? 1 : 0.35))
                    .cornerRadius(3)
            }
            if let selectedDay, let bar = bars.first(where: { $0.day == selectedDay }) {
                RuleMark(x: .value("Day", selectedDay))
                    .foregroundStyle(.secondary.opacity(0.3))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 2) {
                            Text(stats.month.day(selectedDay).dayHeading).font(.caption2).foregroundStyle(.secondary)
                            Text(Decimal(bar.value).money(currency)).font(.caption.weight(.semibold))
                        }
                        .padding(6)
                        .background(.background, in: RoundedRectangle(cornerRadius: 8))
                        .shadow(radius: 2)
                    }
            }
        }
        // Int domain to match the Int x values (a Double domain silently plots nothing).
        .chartXScale(domain: 0...(stats.month.dayCount + 1))
        .chartXAxis {
            AxisMarks(values: [1, 8, 15, 22, 29].filter { $0 <= stats.month.dayCount }) { _ in
                AxisValueLabel()
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine().foregroundStyle(.secondary.opacity(0.2))
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(amount, format: .currency(code: currency).precision(.fractionLength(0)))
                    }
                }
            }
        }
        .chartXSelection(value: $selectedDay)
        .frame(height: 170)
        .padding(.vertical, 8)
        .accessibilityLabel("Spending per day in \(stats.month.title)")
    }
}
