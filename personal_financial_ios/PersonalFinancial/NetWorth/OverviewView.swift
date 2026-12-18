import SwiftUI
import PersonalFinancialKit

struct OverviewView: View {
    @Environment(SessionStore.self) private var session
    @Environment(NavigationCoordinator.self) private var coordinator

    @State var model: OverviewModel
    @State private var range: NetWorthRange = .all
    @State private var creatingKind: AssetKind?

    var body: some View {
        
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("What you own minus debts and expenses.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    InvestorProfileBanner()
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
            }
            
            if let message = model.loadError, model.summary == nil {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    Button("Try again") { Task { await model.load() } }
                }
            } else if let summary = model.summary {
                if summary.assetCount + summary.liabilityCount + summary.expenseCount + summary.missingRates.count == 0 {
                    Section {
                        ContentUnavailableView {
                            Label("Let’s work out your net worth", systemImage: "scalemass")
                        } description: {
                            Text("Add what you own, what you owe, and your expenses. Your net worth is assets minus debts and expenses — and you’ll see it change over time.")
                        } actions: {
                            HStack(spacing: 12) {
                                Button {
                                    coordinator.requireInvestorProfile(session: session) { creatingKind = .asset }
                                } label: {
                                    Label("Add an asset", systemImage: "plus")
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.brand)
                                
                                Button {
                                    coordinator.requireInvestorProfile(session: session) { creatingKind = .liability }
                                } label: {
                                    Label("Add a debt", systemImage: "plus")
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .containerRelativeFrame(.vertical) { length, _ in
                            max(length - 120, 280)
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                } else {
                    if let message = model.loadError {
                        Section {
                            Label(message, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.red)
                        }
                    }
                    
                    if !summary.missingRates.isEmpty {
                        Section {
                            Label {
                                Text("Some items aren’t counted. There’s no exchange rate from \(summary.missingRates.joined(separator: ", ")) to \(summary.currency).")
                            } icon: {
                                Image(systemName: "exclamationmark.triangle.fill")
                            }
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                        }
                    }
                    
                    netWorthSection(summary)
                    totalsSection(summary)
                    breakdownSection(
                        title: "Assets by category",
                        rows: summary.byCategory.filter { $0.kind == .asset },
                        total: summary.totalAssets,
                        currency: summary.currency,
                        emptyText: "No assets yet.",
                        emptyCTA: "Add assets",
                        targetSection: .assets
                    )
                    breakdownSection(
                        title: "Debts by category",
                        rows: summary.byCategory.filter { $0.kind == .liability },
                        total: summary.totalLiabilities,
                        currency: summary.currency,
                        emptyText: "No debts recorded.",
                        emptyCTA: "Add debts",
                        targetSection: .debts
                    )
                    
                    Section {
                        Label("Totals in \(summary.currency), converted with \(summary.fx.source) from \(summary.fx.asOf.mediumDate). Past values use the closest recorded rate on or before each date.", systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Section {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .insetGroupedList()
        .navigationTitle("Overview")
        .toolbar {
            ToolbarItem(placement: .trailingAction) {
                HStack(spacing: 12) {
                    Menu {
                        Button("Add asset", systemImage: "building.columns") {
                            coordinator.requireInvestorProfile(session: session) { creatingKind = .asset }
                        }
                        Button("Add debt", systemImage: "creditcard") {
                            coordinator.requireInvestorProfile(session: session) { creatingKind = .liability }
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add asset or debt")
                    AccountMenu()
                }
            }
        }
        .refreshable { await model.load() }
        .onReceive(NotificationCenter.default.publisher(for: .holdingsDidChange)) { _ in
            Task { await model.load() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .expensesDidChange)) { _ in
            Task { await model.load() }
        }
        .task(id: model.baseCurrency) { await model.load() }
        .sheet(item: $creatingKind) { kind in
            CreateAssetSheet(kind: kind)
        }
    }

    @ViewBuilder
    private func netWorthSection(_ summary: NetWorthSummary) -> some View {
        let points = summary.sliceHistory(range: range)
        let chartPoints = points.compactMap { point -> ValueLineChart.Point? in
            guard let date = CalendarDay.date(from: point.date) else { return nil }
            return ValueLineChart.Point(day: point.date, date: date, value: point.netWorth)
        }

        Section {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Net worth")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            #if os(iOS)
                            Text(summary.netWorth.money(summary.currency))
                                .font(.system(.title2, design: .rounded, weight: .bold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .contentTransition(.numericText())
                            #endif
                            #if os(macOS)
                            Text(summary.netWorth.money(summary.currency))
                                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .contentTransition(.numericText())
                            #endif
                        }
                        Spacer(minLength: 0)
                        Picker("Time range", selection: $range) {
                            ForEach(NetWorthRange.allCases) { r in
                                Text(r.label).tag(r)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 150)
                    }

                    if let first = points.first, let last = points.last, points.count > 1 {
                        HStack(spacing: 6) {
                            ChangeBadge(
                                current: last.netWorth,
                                previous: first.netWorth,
                                currency: summary.currency,
                                showAmount: true
                            )
                            .layoutPriority(1)
                            Text("since \(first.date.mediumDate)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    } else if let asOf = summary.asOf {
                        Text("as of \(asOf.mediumDate)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if chartPoints.count >= 2 {
                    ValueLineChart(
                        points: chartPoints,
                        currency: summary.currency,
                        accessibilityTitle: "Net worth history"
                    )
                } else {
                    Text(
                        summary.history.count < 2
                        ? "Record assets, debts, or expenses on different dates to see your net worth change over time."
                        : "No changes in this period. Try a longer range."
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 110)
                    .padding(.horizontal)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                            .foregroundStyle(.secondary.opacity(0.35))
                    )
                }
            }
            .padding(.vertical, 6)
        }
    }

    private func totalsSection(_ summary: NetWorthSummary) -> some View {
        Section {
            Button {
                coordinator.navigate(to: .assets)
            } label: {
                totalRow(
                    title: "Assets",
                    icon: "building.columns",
                    value: summary.totalAssets.money(summary.currency),
                    detail: "\(summary.assetCount) \(summary.assetCount == 1 ? "item" : "items")"
                )
            }
            .buttonStyle(.plain)

            Button {
                coordinator.navigate(to: .debts)
            } label: {
                totalRow(
                    title: "Debts",
                    icon: "creditcard",
                    value: summary.totalLiabilities.money(summary.currency),
                    detail: "\(summary.liabilityCount) \(summary.liabilityCount == 1 ? "item" : "items")"
                )
            }
            .buttonStyle(.plain)

            Button {
                coordinator.navigate(to: .expenses)
            } label: {
                totalRow(
                    title: "Expenses",
                    icon: "receipt",
                    value: summary.totalExpenses.money(summary.currency),
                    detail: "\(summary.expenseCount) \(summary.expenseCount == 1 ? "expense" : "expenses")"
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func totalRow(title: String, icon: String, value: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 36, height: 36)
                .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(value)
                .font(.headline.weight(.semibold))
                .monospacedDigit()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func breakdownSection(
        title: String,
        rows: [CategoryTotal],
        total: Decimal,
        currency: String,
        emptyText: String,
        emptyCTA: String,
        targetSection: AppSection
    ) -> some View {
        Section(title) {
            if rows.isEmpty {
                HStack {
                    Text(emptyText)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(emptyCTA) {
                        coordinator.navigate(to: targetSection)
                    }
                    .font(.subheadline.weight(.medium))
                }
            } else {
                ForEach(rows) { row in
                    let share = total > 0
                        ? NSDecimalNumber(decimal: row.value).doubleValue / NSDecimalNumber(decimal: total).doubleValue
                        : 0
                    HStack(spacing: 12) {
                        AssetCategoryIcon(category: row.category)
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("\(row.category.label) \(Text("\(row.count)").foregroundStyle(.secondary))")
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Text(row.value.money(currency))
                                    .font(.subheadline)
                                    .monospacedDigit()
                                Text("\(Int((share * 100).rounded()))%")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                    .frame(width: 34, alignment: .trailing)
                            }
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color(.secondarySystemFill))
                                    Capsule().fill(Color.brand)
                                        .frame(width: max(geo.size.width * share, share > 0 ? 4 : 0))
                                }
                            }
                            .frame(height: 6)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}
