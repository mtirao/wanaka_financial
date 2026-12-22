import SwiftUI
import PersonalFinancialKit

struct AssetDetailView: View {
    @Environment(SessionStore.self) private var session
    @Environment(NavigationCoordinator.self) private var coordinator
    @Environment(\.dismiss) private var dismiss

    @State var model: AssetDetailModel
    @State private var activeSheet: ActiveSheet?
    @State private var confirmDeleteAsset = false
    @State private var pendingDeleteValuation: Valuation?
    @State private var actionError: String?
    @State private var isDeleting = false

    enum ActiveSheet: Identifiable {
        case addValuation(Asset)
        case editAsset(Asset)
        case equityInsights(Asset)

        var id: String {
            switch self {
            case .addValuation(let asset): "val-\(asset.id)"
            case .editAsset(let asset): "edit-\(asset.id)"
            case .equityInsights(let asset): "insights-\(asset.id)"
            }
        }
    }

    var body: some View {
        List {
            if let message = model.loadError, model.asset == nil {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    if !model.isNotFound {
                        Button("Try again") { Task { await model.load() } }
                    }
                }
            } else if let asset = model.asset {
                headerSection(asset)
                chartSection(asset)
                historySection(asset)
            } else {
                Section {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .insetGroupedList()
        .navigationTitle(model.asset?.name ?? model.kind.singular.capitalized)
        .inlineNavigationTitle()
        .toolbar {
            if let asset = model.asset {
                ToolbarItem(placement: .trailingAction) {
                    HStack(spacing: 12) {
                        if asset.kind == .asset && asset.category == .equity {
                            Button {
                                activeSheet = .equityInsights(asset)
                            } label: {
                                Label("Equity insights", systemImage: "sparkles")
                            }
                            .accessibilityLabel("Equity insights")
                        }

                        Button {
                            coordinator.requireInvestorProfile(session: session) {
                                activeSheet = .addValuation(asset)
                            }
                        } label: {
                            Label("Update \(asset.kind.valueNoun)", systemImage: "plus")
                        }

                        Menu {
                            Button("Edit \(asset.kind.singular)", systemImage: "pencil") {
                                coordinator.requireInvestorProfile(session: session) {
                                    activeSheet = .editAsset(asset)
                                }
                            }
                            Button("Delete \(asset.kind.singular)", systemImage: "trash", role: .destructive) {
                                confirmDeleteAsset = true
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("\(asset.kind.singular.capitalized) actions")
                    }
                }
            }
        }
        .refreshable { await model.load() }
        .onReceive(NotificationCenter.default.publisher(for: .holdingsDidChange)) { _ in
            Task { await model.load() }
        }
        .task(id: model.assetId) { await model.load() }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .addValuation(let asset):
                AddValuationSheet(asset: asset)
            case .editAsset(let asset):
                EditAssetSheet(asset: asset)
            case .equityInsights(let asset):
                EquityInsightsSheet(asset: asset)
            }
        }
        .confirmationDialog(
            "Delete \(model.asset?.name ?? model.kind.singular)?",
            isPresented: $confirmDeleteAsset,
            titleVisibility: .visible
        ) {
            Button("Delete \(model.kind.singular)", role: .destructive) {
                deleteAsset()
            }
        } message: {
            Text("The \(model.kind.singular) and its entire \(model.kind.valueNoun) history will be permanently removed.")
        }
        .confirmationDialog(
            "Delete this \(model.kind.valueNoun)?",
            isPresented: Binding(
                get: { pendingDeleteValuation != nil },
                set: { if !$0 { pendingDeleteValuation = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDeleteValuation
        ) { valuation in
            Button("Delete \(model.kind.valueNoun)", role: .destructive) {
                deleteValuation(valuation)
            }
        } message: { valuation in
            if let asset = model.asset {
                Text("\(valuation.value.money(asset.currency)) recorded for \(valuation.valuedAt.mediumDate) will be removed from the history.")
            }
        }
        .alert("Couldn’t complete that", isPresented: Binding(
            get: { actionError != nil },
            set: { if !$0 { actionError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(actionError ?? "")
        }
    }

    private func headerSection(_ asset: Asset) -> some View {
        Section {
            HStack(spacing: 14) {
                AssetCategoryIcon(category: asset.category, size: .large)
                VStack(alignment: .leading, spacing: 4) {
                    Text(asset.name)
                        .font(.title3.weight(.bold))
                    Text(detailSubtitle(asset))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if asset.kind == .asset && asset.category == .equity {
                        if asset.quantity != nil {
                            Label("Auto-synced daily at market close", systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.brand)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.brand.opacity(0.12), in: Capsule())
                        } else {
                            Text("Add shares in Edit to enable daily auto-sync")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func detailSubtitle(_ asset: Asset) -> String {
        var parts = [asset.category.label]
        if let quantity = asset.quantity {
            parts.append(quantity.sharesLabel)
        }
        parts.append(asset.currency)
        if let notes = asset.notes, !notes.isEmpty {
            parts.append(notes)
        }
        return parts.joined(separator: " · ")
    }

    private func chartDate(for valuation: Valuation) -> Date? {
        guard let baseDay = CalendarDay.date(from: valuation.valuedAt) else { return nil }
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]
        guard let created = isoFrac.date(from: valuation.createdAt) ?? isoPlain.date(from: valuation.createdAt) else {
            return baseDay
        }
        let cal = Calendar.current
        let dayParts = cal.dateComponents([.year, .month, .day], from: baseDay)
        let timeParts = cal.dateComponents([.hour, .minute, .second, .nanosecond], from: created)
        var combined = DateComponents()
        combined.year = dayParts.year
        combined.month = dayParts.month
        combined.day = dayParts.day
        combined.hour = timeParts.hour
        combined.minute = timeParts.minute
        combined.second = timeParts.second
        combined.nanosecond = timeParts.nanosecond
        return cal.date(from: combined) ?? baseDay
    }

    private func chartSection(_ asset: Asset) -> some View {
        let isAsset = asset.kind == .asset
        let chartPoints = model.valuations.compactMap { v -> ValueLineChart.Point? in
            guard let date = chartDate(for: v) else { return nil }
            return ValueLineChart.Point(id: v.id, day: v.valuedAt, date: date, value: v.value)
        }

        return Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(isAsset ? (asset.category == .equity && asset.quantity != nil ? "Total value" : "Current value") : "Current balance")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(asset.totalCurrentValue.money(asset.currency))
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .monospacedDigit()
                    ChangeBadge(
                        current: asset.totalCurrentValue,
                        previous: asset.totalPreviousValue,
                        currency: asset.currency,
                        showAmount: true,
                        positiveIsGood: isAsset
                    )
                }

                if asset.category == .equity, let quantity = asset.quantity {
                    Text("\(quantity.sharesLabel) × \(asset.currentValue.money(asset.currency))/share · as of \(asset.currentValueDate.mediumDate)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else {
                    Text("as of \(asset.currentValueDate.mediumDate)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if chartPoints.count >= 2 {
                    ValueLineChart(
                        points: chartPoints,
                        currency: asset.currency,
                        accessibilityTitle: "\(asset.name) \(asset.kind.valueNoun) history"
                    )
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .font(.title3)
                            .foregroundStyle(.tertiary)
                        Text("Add another \(asset.kind.valueNoun) to see how this \(asset.kind.singular) changes over time.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, minHeight: 110)
                    .padding(.horizontal)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                            .foregroundStyle(.secondary.opacity(0.35))
                    )
                }

                if asset.kind == .asset && asset.category == .equity {
                    Button {
                        activeSheet = .equityInsights(asset)
                    } label: {
                        Label("Equity insights", systemImage: "sparkles")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    .tint(.brand)
                    .padding(.top, 4)
                }

                Button {
                    coordinator.requireInvestorProfile(session: session) {
                        activeSheet = .addValuation(asset)
                    }
                } label: {
                    Label("Update \(asset.kind.valueNoun)", systemImage: "plus")
                }
                .buttonStyle(BrandButtonStyle())
                .padding(.top, asset.kind == .asset && asset.category == .equity ? 0 : 4)
            }
            .listRowSeparator(.hidden)
            .padding(.vertical, 6)
        }
    }

    private func historySection(_ asset: Asset) -> some View {
        let canDelete = model.valuations.count > 1
        return Section {
            ForEach(Array(model.valuations.enumerated()), id: \.element.id) { index, valuation in
                let older = index + 1 < model.valuations.count ? model.valuations[index + 1] : nil
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(valuation.valuedAt.mediumDate)
                                .font(.body.weight(.medium))
                            if index == 0 {
                                Text("Current")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.brand)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.brand.opacity(0.12), in: Capsule())
                            }
                        }
                        if let note = valuation.note, !note.isEmpty {
                            Text(note)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    VStack(alignment: .trailing, spacing: 3) {
                        Text(valuation.value.money(asset.currency))
                            .font(.body.weight(.semibold))
                            .monospacedDigit()
                        ChangeBadge(
                            current: valuation.value,
                            previous: older?.value,
                            currency: asset.currency,
                            positiveIsGood: asset.kind == .asset
                        )
                    }

                    if canDelete {
                        Button(role: .destructive) {
                            pendingDeleteValuation = valuation
                        } label: {
                            Image(systemName: "trash")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Delete \(asset.kind.valueNoun) from \(valuation.valuedAt.mediumDate)")
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    if canDelete {
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            pendingDeleteValuation = valuation
                        }
                    }
                }
            }
        } header: {
            HStack {
                Text(asset.kind == .asset ? "Value history" : "Balance history")
                Spacer()
                Text("\(model.valuations.count) \(model.valuations.count == 1 ? "entry" : "entries")")
            }
        }
    }

    private func deleteAsset() {
        guard !isDeleting else { return }
        isDeleting = true
        Task {
            defer { isDeleting = false }
            do {
                try await model.deleteAsset()
                dismiss()
            } catch {
                actionError = (error as? APIError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func deleteValuation(_ valuation: Valuation) {
        Task {
            do {
                try await model.deleteValuation(valuation)
            } catch {
                actionError = (error as? APIError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
