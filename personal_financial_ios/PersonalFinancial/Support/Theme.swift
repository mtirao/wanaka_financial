import SwiftUI
import PersonalFinancialKit

extension Color {
    /// brand-600 (#059669) — the React app's emerald.
    static let brand = Color(red: 5 / 255, green: 150 / 255, blue: 105 / 255)
    static let brandSky = Color(red: 14 / 255, green: 165 / 255, blue: 233 / 255)
}

extension ShapeStyle where Self == LinearGradient {
    /// emerald → sky, as on the web login and primary buttons.
    static var brandGradient: LinearGradient {
        LinearGradient(colors: [Color(red: 16 / 255, green: 185 / 255, blue: 129 / 255), .brandSky],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

extension Decimal {
    func money(_ currency: String) -> String {
        formatted(.currency(code: currency))
    }

    func signedMoney(_ currency: String) -> String {
        self == 0 ? money(currency) : formatted(.currency(code: currency).sign(strategy: .always()))
    }
}

extension String {
    /// "Wed, Dec 2" for a `YYYY-MM-DD` day.
    var dayHeading: String {
        CalendarDay.date(from: self)?.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) ?? self
    }

    /// "Dec 2, 2026" for a `YYYY-MM-DD` day.
    var mediumDate: String {
        CalendarDay.date(from: self)?.formatted(date: .abbreviated, time: .omitted) ?? self
    }
}

extension Month {
    /// "December 2026"
    var title: String {
        CalendarDay.date(from: firstDay)?.formatted(.dateTime.month(.wide).year()) ?? description
    }

    var shortName: String {
        CalendarDay.date(from: firstDay)?.formatted(.dateTime.month(.wide)) ?? description
    }
}

/// Primary call-to-action style: brand gradient, rounded, full width.
struct BrandButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(.brandGradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.5)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct ErrorBanner: View {
    let message: String

    var body: some View {
        Label(message, systemImage: "exclamationmark.circle.fill")
            .font(.subheadline)
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .combine)
    }
}

struct CategoryIcon: View {
    let category: ExpenseCategory

    var body: some View {
        Image(systemName: category.symbol)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 40, height: 40)
            .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct AssetCategoryIcon: View {
    enum Size { case medium, large }

    let category: AssetCategory
    var size: Size = .medium

    var body: some View {
        let side: CGFloat = size == .large ? 56 : 40
        let corner: CGFloat = size == .large ? 16 : 11
        let fontSize: CGFloat = size == .large ? 24 : 17
        Image(systemName: category.symbol)
            .font(.system(size: fontSize, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: side, height: side)
            .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: corner, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct ChangeBadge: View {
    let current: Decimal
    let previous: Decimal?
    let currency: String
    var showAmount = false
    var positiveIsGood = true

    var body: some View {
        if let previous {
            let delta = current - previous
            let isUp = delta > 0
            let isDown = delta < 0
            let good = positiveIsGood ? isUp : isDown
            let ratio: Double? = previous != 0
                ? NSDecimalNumber(decimal: delta).doubleValue / abs(NSDecimalNumber(decimal: previous).doubleValue)
                : nil
            let percentText = ratio.map {
                $0.formatted(.percent.precision(.fractionLength(0...1)).sign(strategy: .always(includingZero: false)))
            }

            HStack(spacing: 3) {
                Image(systemName: isUp ? "arrow.up.right" : isDown ? "arrow.down.right" : "minus")
                    .font(.caption2.weight(.bold))
                Text(labelText(delta: delta, percent: percentText))
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(delta == 0 ? Color.secondary : good ? Color.brand : Color.red)
            .background(
                (delta == 0 ? Color(.secondarySystemFill) : good ? Color.brand.opacity(0.12) : Color.red.opacity(0.12)),
                in: Capsule()
            )
        } else {
            Text("First value")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func labelText(delta: Decimal, percent: String?) -> String {
        if showAmount {
            if let percent {
                return "\(delta.signedMoney(currency)) · \(percent)"
            }
            return delta.signedMoney(currency)
        }
        return percent ?? delta.signedMoney(currency)
    }
}
