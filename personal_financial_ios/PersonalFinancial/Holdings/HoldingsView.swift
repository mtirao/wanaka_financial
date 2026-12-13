import SwiftUI
import PersonalFinancialKit

struct HoldingsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(NavigationCoordinator.self) private var coordinator

    @State var model: HoldingsModel
    @State private var creating = false

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(
                        model.kind == .asset
                        ? "Everything you own and what it’s worth."
                        : "Everything you owe and how much is left."
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    InvestorProfileBanner()
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
            }

            if let message = model.loadError, !model.hasLoaded {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    Button("Try again") { Task { await model.load() } }
                }
            } else if !model.hasLoaded {
                Section {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            } else if model.items.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No \(model.kind.plural) yet", systemImage: model.kind == .asset ? "building.columns" : "creditcard")
                    } description: {
                        Text(
                            model.kind == .asset
                            ? "Add what you own — cash, bank accounts, stocks, crypto, property, vehicles — and keep their value up to date over time."
                            : "Add what you owe — mortgage, loans, credit cards — and update the balance as you pay it down."
                        )
                    } actions: {
                        Button {
                            coordinator.requireInvestorProfile(session: session) { creating = true }
                        } label: {
                            Label("Add \(model.kind.singular)", systemImage: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.brand)
                    }
                    .listRowBackground(Color.clear)
                }
                .frame(maxWidth: .infinity)
                .containerRelativeFrame(.vertical) { length, _ in
                    max(length - 120, 280)
                }
                .listRowInsets(EdgeInsets())
            } else {
                if let message = model.loadError {
                    Section {
                        Label(message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }

                summarySection
                itemsSection
            }
        }
        .insetGroupedList()
        .navigationTitle("Your \(model.kind.plural)")
        .toolbar {
            ToolbarItem(placement: .trailingAction) {
                HStack(spacing: 12) {
                    Button {
                        coordinator.requireInvestorProfile(session: session) { creating = true }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add \(model.kind.singular)")
                    AccountMenu()
                }
            }
        }
        .refreshable { await model.load() }
        .onReceive(NotificationCenter.default.publisher(for: .holdingsDidChange)) { _ in
            Task { await model.load() }
        }
        .task(id: "\(model.kind.rawValue)-\(model.baseCurrency)") { await model.load() }
        .sheet(isPresented: $creating) {
            CreateAssetSheet(kind: model.kind)
        }
    }

    private var summarySection: some View {
        let summary = model.totalSummary
        return Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.kind == .asset ? "Total value" : "Total owed")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(model.fx != nil ? summary.total.money(model.baseCurrency) : "—")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .monospacedDigit()

                if !summary.missing.isEmpty {
                    Text("Excludes \(summary.missing.joined(separator: ", ")) (no exchange rate)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else if model.mixedCurrencies, let fx = model.fx {
                    Text("Converted to \(model.baseCurrency) · \(fx.source)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("In \(model.baseCurrency)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.kind.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("\(model.items.count)")
                        .font(.headline)
                        .monospacedDigit()
                    Text("across \(model.categoryCount) \(model.categoryCount == 1 ? "category" : "categories")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let latest = model.latestItem {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Last update")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(latest.currentValueDate.mediumDate)
                            .font(.headline)
                        Text(latest.name)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var itemsSection: some View {
        Section {
            ForEach(model.sortedItems) { item in
                NavigationLink {
                    AssetDetailView(
                        model: AssetDetailModel(
                            assetId: item.id,
                            fallbackKind: model.kind,
                            session: session
                        )
                    )
                } label: {
                    holdingRow(item)
                }
            }
        }
    }

    private func holdingRow(_ item: Asset) -> some View {
        let converted = item.currency != model.baseCurrency ? model.convertedValue(for: item) : nil
        return HStack(spacing: 12) {
            AssetCategoryIcon(category: item.category)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(subtitle(for: item, converted: converted))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(item.totalCurrentValue.money(item.currency))
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                HStack(spacing: 6) {
                    Text("as of \(item.currentValueDate.mediumDate)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    ChangeBadge(
                        current: item.totalCurrentValue,
                        previous: item.totalPreviousValue,
                        currency: item.currency,
                        positiveIsGood: model.kind == .asset
                    )
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func subtitle(for item: Asset, converted: Decimal?) -> String {
        var parts = [item.category.label]
        if let quantity = item.quantity {
            parts.append(quantity.sharesLabel)
        }
        if let converted {
            parts.append("≈ \(converted.money(model.baseCurrency))")
        }
        return parts.joined(separator: " · ")
    }
}
