import SwiftUI
import PersonalFinancialKit

/// Category totals with thin share bars (identity from the label, one color).
struct CategoryBreakdownView: View {
    let stats: MonthStats
    let currency: String

    var body: some View {
        ForEach(stats.categories) { row in
            let share = stats.total > 0 ? NSDecimalNumber(decimal: row.total / stats.total).doubleValue : 0
            HStack(spacing: 12) {
                CategoryIcon(category: row.category)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(row.category.label)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(1)
                        Text("\(row.count)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                        Spacer(minLength: 4)
                        Text(row.total.money(currency))
                            .font(.subheadline)
                            .monospacedDigit()
                            .lineLimit(1)
                        Text(share.formatted(.percent.precision(.fractionLength(0))))
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(width: 38, alignment: .trailing)
                    }
                    GeometryReader { proxy in
                        Capsule().fill(Color(.secondarySystemFill))
                            .overlay(alignment: .leading) {
                                Capsule().fill(Color.brand).frame(width: max(proxy.size.width * share, share > 0 ? 4 : 0))
                            }
                    }
                    .frame(height: 6)
                }
            }
            .padding(.vertical, 4)
            .listRowSeparator(.hidden)
            .accessibilityElement(children: .combine)
        }
    }
}

/// A transaction: icon, description (or category), amount in its currency and ≈ base.
struct ExpenseRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let expense: Expense
    let fx: FxRates?
    /// Set when the expense is waiting in the offline outbox.
    var pending: PendingExpense? = nil

    var body: some View {
        Group {
            #if os(iOS)
            if dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 12) {
                    CategoryIcon(category: expense.category)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(expense.category.label)
                            .font(.body.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(expense.amount.money(expense.currency))
                            .font(.body.weight(.semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                HStack(spacing: 12) {
                    CategoryIcon(category: expense.category)
                    VStack(alignment: .leading) {
                        Text(expense.category.label)
                            .font(.body.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true)
                        if let description = expense.description {
                            Text(description)
                                .font(.caption)
                                .fixedSize(horizontal: false, vertical: true)
                                .foregroundColor(Color.brand)
                        }
                    }
                    Spacer(minLength: 8)
                    Text(expense.amount.money(expense.currency))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .layoutPriority(1)
                }
            }
            #else
            if dynamicTypeSize.isAccessibilitySize {
                HStack(alignment: .top, spacing: 12) {
                    CategoryIcon(category: expense.category)
                    VStack(alignment: .leading, spacing: 6) {
                        leadingContent
                        amountContent(alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                HStack(spacing: 12) {
                    CategoryIcon(category: expense.category)
                    leadingContent
                    Spacer(minLength: 8)
                    amountContent(alignment: .trailing)
                        .layoutPriority(1)
                }
            }
            #endif
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the expense to edit or delete it")
    }

    #if !os(iOS)
    private var leadingContent: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(expense.description ?? expense.category.label)
                .font(.body.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            if let pending {
                Label(pending.isRejected ? "Couldn’t sync — tap to fix" : "Waiting to sync",
                      systemImage: pending.isRejected ? "exclamationmark.icloud" : "clock.arrow.circlepath")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(pending.isRejected ? Color.red : Color.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else if expense.description != nil || expense.shoppingListId != nil {
                subtitleContent
            }
        }
    }

    @ViewBuilder
    private var subtitleContent: some View {
        if expense.description != nil && expense.shoppingListId != nil {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    categorySubtitle
                        .fixedSize(horizontal: true, vertical: false)
                    shoppingListBadge
                        .fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 2) {
                    categorySubtitle
                        .fixedSize(horizontal: false, vertical: true)
                    shoppingListBadge
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else if expense.description != nil {
            categorySubtitle
                .fixedSize(horizontal: false, vertical: true)
        } else if expense.shoppingListId != nil {
            shoppingListBadge
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var categorySubtitle: some View {
        Text(expense.category.label)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    private var shoppingListBadge: some View {
        Label("Shopping list", systemImage: "cart")
            .font(.caption2.weight(.medium))
            .foregroundStyle(Color.brand)
    }

    private func amountContent(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(expense.amount.money(expense.currency))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let fx, expense.currency != fx.base, let converted = fx.convert(expense.amount, from: expense.currency) {
                Text("≈ \(converted.money(fx.base))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }
    #endif
}

#Preview("Expense Rows") {
    let fx = FxRates(base: "USD", asOf: "2026-12-10", source: "ECB", rates: ["EUR": 0.92, "ARS": 1020])
    let pendingJSON = """
    {"id":"00000000-0000-0000-0000-000000000001","userId":"u1","input":{"date":"2026-12-10","amount":85.40,"currency":"EUR","category":"utilities","description":"Monthly electricity and internet bill"},"queuedAt":"2026-12-10T10:00:00Z","attempts":1,"rejection":"Invalid category"}
    """
    let pendingDecoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
    let pendingItem = try? pendingDecoder.decode(PendingExpense.self, from: Data(pendingJSON.utf8))
    List {
        Section("Wed, Dec 10") {
            Button {} label: {
                ExpenseRow(
                    expense: Expense(id: "1", date: "2026-12-10", amount: 14.50, currency: "USD", category: .dining, description: "Coffee & croissant", createdAt: "", updatedAt: ""),
                    fx: fx
                )
            }
            .buttonStyle(.plain)

            Button {} label: {
                ExpenseRow(
                    expense: Expense(id: "2", date: "2026-12-10", amount: 125_430.50, currency: "ARS", category: .groceries, description: "Weekly groceries at Carrefour & local bakery", shoppingListId: "list1", createdAt: "", updatedAt: ""),
                    fx: fx
                )
            }
            .buttonStyle(.plain)

            Button {} label: {
                ExpenseRow(
                    expense: Expense(id: "3", date: "2026-12-10", amount: 1_240.99, currency: "EUR", category: .transportation, description: "Train tickets & airport transfer for holiday trip", shoppingListId: "list2", createdAt: "", updatedAt: ""),
                    fx: fx
                )
            }
            .buttonStyle(.plain)

            if let pendingItem {
                Button {} label: {
                    ExpenseRow(
                        expense: pendingItem.asExpense,
                        fx: fx,
                        pending: pendingItem
                    )
                }
                .buttonStyle(.plain)
            }

            Button {} label: {
                ExpenseRow(
                    expense: Expense(id: "5", date: "2026-12-10", amount: 49.90, currency: "EUR", category: .utilities, description: nil, shoppingListId: "list3", createdAt: "", updatedAt: ""),
                    fx: fx
                )
            }
            .buttonStyle(.plain)
        }
    }
    .insetGroupedList()
}

