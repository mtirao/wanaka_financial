import Charts
import SwiftUI
import PersonalFinancialKit

/// Time-series line + area chart used by Net Worth Overview and Asset Detail history.
struct ValueLineChart: View {
    struct Point: Identifiable, Equatable {
        let id: String
        let day: String
        let date: Date
        let value: Decimal
        var doubleValue: Double { NSDecimalNumber(decimal: value).doubleValue }

        init(id: String? = nil, day: String, date: Date, value: Decimal) {
            self.id = id ?? day
            self.day = day
            self.date = date
            self.value = value
        }
    }

    let points: [Point]
    let currency: String
    let accessibilityTitle: String

    @State private var selectedDate: Date?

    private var sortedPoints: [Point] {
        points.sorted { $0.date < $1.date }
    }

    private var activePoint: Point? {
        guard let selectedDate, !sortedPoints.isEmpty else { return nil }
        return sortedPoints.min {
            abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate))
        }
    }

    private var yDomain: ClosedRange<Double> {
        let values = sortedPoints.map(\.doubleValue)
        let minVal = values.min() ?? 0
        let maxVal = values.max() ?? 0
        if minVal == maxVal {
            let pad = max(abs(minVal) * 0.1, 10)
            return (minVal - pad)...(maxVal + pad)
        }
        let span = maxVal - minVal
        return (minVal - span * 0.1)...(maxVal + span * 0.1)
    }

    var body: some View {
        let ordered = sortedPoints
        let showDots = ordered.count <= 24
        let hasSameDayPoints = Set(ordered.map(\.day)).count < ordered.count
        let allSameDay = ordered.first?.day == ordered.last?.day
        Chart {
            if yDomain.lowerBound < 0 && yDomain.upperBound > 0 {
                RuleMark(y: .value("Zero", 0))
                    .foregroundStyle(.secondary.opacity(0.35))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }

            ForEach(ordered) { point in
                AreaMark(
                    x: .value("Date", point.date),
                    yStart: .value("Baseline", yDomain.lowerBound),
                    yEnd: .value("Value", point.doubleValue)
                )
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.brand.opacity(0.18), Color.brand.opacity(0.01)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .interpolationMethod(.linear)

                LineMark(
                    x: .value("Date", point.date),
                    y: .value("Value", point.doubleValue)
                )
                .foregroundStyle(Color.brand)
                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                .interpolationMethod(.linear)

                if showDots || point.id == ordered.last?.id || point.id == activePoint?.id {
                    PointMark(
                        x: .value("Date", point.date),
                        y: .value("Value", point.doubleValue)
                    )
                    .foregroundStyle(Color.brand)
                    .symbolSize(point.id == activePoint?.id ? 64 : 28)
                }
            }

            if let active = activePoint {
                RuleMark(x: .value("Selected", active.date))
                    .foregroundStyle(.secondary.opacity(0.35))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        VStack(spacing: 2) {
                            Text(
                                hasSameDayPoints
                                ? active.date.formatted(date: .abbreviated, time: .shortened)
                                : active.day.mediumDate
                            )
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(active.value.money(currency))
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .shadow(radius: 2)
                    }
            }
        }
        .chartYScale(domain: yDomain)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(.secondary.opacity(0.18))
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(amount, format: .currency(code: currency).precision(.fractionLength(0)))
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { value in
                if allSameDay {
                    AxisValueLabel(format: .dateTime.hour().minute())
                } else {
                    AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                }
            }
        }
        .chartXSelection(value: $selectedDate)
        .frame(height: 190)
        .padding(.vertical, 6)
        .accessibilityLabel(accessibilityTitle)
    }
}
