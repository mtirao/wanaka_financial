import SwiftUI
import PersonalFinancialKit

struct EquityInsightsSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(NavigationCoordinator.self) private var coordinator
    @Environment(\.dismiss) private var dismiss

    let asset: Asset

    private enum LoadState {
        case loading
        case loaded(EquityInsight)
        case failed(String)

        var insight: EquityInsight? {
            if case .loaded(let value) = self { return value }
            return nil
        }
    }

    @State private var loadState: LoadState = .loading
    @State private var isRefreshing = false
    @State private var isSaving = false
    @State private var actionError: String?
    @State private var didUpdateValue = false
    @State private var savedCount = 0

    private var ticker: String {
        asset.name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    var body: some View {
        NavigationStack {
            Group {
                switch loadState {
                case .loading:
                    VStack(spacing: 14) {
                        ProgressView()
                            .controlSize(.large)
                        Text("Fetching market data & generating narrative via \(session.preferences.equityAiProvider.shortLabel) (\(session.preferences.effectiveAiModel))…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Text("Analyzing \(ticker)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(32)

                case .failed(let message):
                    VStack(spacing: 16) {
                        ErrorBanner(message: message)
                        Button {
                            Task { await loadInsight(showFullLoading: true) }
                        } label: {
                            Label("Try again", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.brand)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)

                case .loaded(let insight):
                    contentView(insight)
                }
            }
            .navigationTitle("\(ticker) insights")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                if loadState.insight != nil {
                    ToolbarItem(placement: .trailingAction) {
                        Button {
                            Task { await loadInsight(showFullLoading: false) }
                        } label: {
                            if isRefreshing {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                        }
                        .disabled(isRefreshing || isSaving)
                        .accessibilityLabel("Refresh insights")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let insight = loadState.insight {
                    bottomActionBar(insight)
                }
            }
            .sensoryFeedback(.success, trigger: savedCount)
            .interactiveDismissDisabled(isSaving)
            .task {
                await loadInsight(showFullLoading: true)
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 540, minHeight: 540, idealHeight: 640)
        #endif
    }

    private func contentView(_ insight: EquityInsight) -> some View {
        let ind = insight.indicators
        let roundedClose = insight.roundedClose
        let positionTotal: Decimal? = asset.quantity.map { (roundedClose * $0).roundedToCurrency() }
        let columns = [
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10),
        ]

        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if isRefreshing {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Refreshing via \(session.preferences.equityAiProvider.shortLabel) (\(session.preferences.effectiveAiModel))…")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.brand.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                // Hero: latest per-share market close (+ position total when quantity is set) + signal pill
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Latest market close (per share)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .textCase(.uppercase)

                            Text(roundedClose.money(asset.currency))
                                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                                .monospacedDigit()
                        }

                        Spacer(minLength: 8)

                        VStack(alignment: .trailing, spacing: 4) {
                            signalPill(signal: insight.signal, score: insight.score)
                            Text("Composite score")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack(spacing: 8) {
                        ChangeBadge(
                            current: roundedClose,
                            previous: asset.currentValue,
                            currency: asset.currency,
                            showAmount: true,
                            positiveIsGood: true
                        )
                        Text("vs stored \(asset.currentValue.money(asset.currency))/share")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    if let positionTotal, let quantity = asset.quantity {
                        Divider()
                        HStack {
                            Text("Position total (\(quantity.sharesLabel))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(positionTotal.money(asset.currency))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                // AI narrative
                if let summary = insight.aiSummary, !summary.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(
                            "AI Summary · \(session.preferences.equityAiProvider.shortLabel) (\(session.preferences.effectiveAiModel))",
                            systemImage: "sparkles"
                        )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.brand)
                            .textCase(.uppercase)

                        Text(summary)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.brand.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.brand.opacity(0.22), lineWidth: 1)
                    }
                } else if let note = insight.aiNote, !note.isEmpty {
                    Label(note, systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                // Technical indicators
                VStack(alignment: .leading, spacing: 10) {
                    Text("Technical indicators")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .textCase(.uppercase)

                    LazyVGrid(columns: columns, spacing: 10) {
                        metricTile(
                            label: "RSI (14)",
                            value: ind.rsi.map { String(format: "%.1f", $0) } ?? "—"
                        )
                        metricTile(
                            label: "MACD histogram",
                            value: ind.macdHistogram.map {
                                String(format: "%@%.4f", $0 > 0 ? "+" : "", $0)
                            } ?? "—"
                        )
                        metricTile(
                            label: "Bollinger %B",
                            value: ind.bbPctB.map { String(format: "%.2f", $0) } ?? "—",
                            hint: bollingerRangeHint(lower: ind.bbLower, upper: ind.bbUpper)
                        )
                        metricTile(
                            label: "SMA-50",
                            value: ind.sma50.map { $0.money(asset.currency) } ?? "—"
                        )
                        metricTile(
                            label: "SMA-200",
                            value: ind.sma200.map { $0.money(asset.currency) } ?? "—"
                        )
                        metricTile(
                            label: "Volume",
                            value: compactVolume(ind.volume),
                            hint: volumeHint(avg: ind.volumeAvg20d, spike: ind.volumeSpike)
                        )
                    }
                }

                // Signal drivers / reasons
                if !insight.reasons.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Signal drivers")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)

                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(insight.reasons, id: \.self) { reason in
                                HStack(alignment: .top, spacing: 8) {
                                    Circle()
                                        .fill(Color.brand)
                                        .frame(width: 6, height: 6)
                                        .padding(.top, 6)
                                    Text(reason)
                                        .font(.subheadline)
                                        .foregroundStyle(.primary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }

                if let actionError {
                    ErrorBanner(message: actionError)
                }

                if didUpdateValue {
                    Label(
                        "Updated \(asset.name) share value to \(roundedClose.money(asset.currency)) for today.",
                        systemImage: "checkmark.circle.fill"
                    )
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.brand)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Label(
                    "Technical indicators, signals, and AI summaries are for informational purposes only and do not constitute financial, investment, or tax advice.",
                    systemImage: "info.circle"
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
    }

    private func bottomActionBar(_ insight: EquityInsight) -> some View {
        let priceLabel = insight.roundedClose.money(asset.currency)
        return Button {
            updateCurrentValue(using: insight)
        } label: {
            if isSaving {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(.white)
                    Text("Updating…")
                }
            } else {
                Text("Update value to \(priceLabel)")
            }
        }
        .buttonStyle(BrandButtonStyle())
        .disabled(isSaving)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func signalPill(signal: EquitySignal, score: Int) -> some View {
        let color: Color = switch signal {
        case .buy: .brand
        case .hold: .orange
        case .sell: .red
        }
        let icon: String = switch signal {
        case .buy: "arrow.up.right"
        case .hold: "minus"
        case .sell: "arrow.down.right"
        }
        let scoreText = score > 0 ? "+\(score)" : "\(score)"

        return HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption.weight(.bold))
            Text("\(signal.label) · \(scoreText)")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color.opacity(0.14), in: Capsule())
    }

    private func metricTile(label: String, value: String, hint: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if let hint {
                Text(hint)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func bollingerRangeHint(lower: Decimal?, upper: Decimal?) -> String? {
        guard let lower, let upper else { return nil }
        return "\(lower.money(asset.currency)) – \(upper.money(asset.currency))"
    }

    private func compactVolume(_ value: Double) -> String {
        value.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))
    }

    private func volumeHint(avg: Double?, spike: Bool) -> String? {
        guard let avg else { return nil }
        let suffix = spike ? " · Spike" : ""
        return "Avg \(compactVolume(avg))\(suffix)"
    }

    private func loadInsight(showFullLoading: Bool) async {
        if showFullLoading {
            loadState = .loading
        } else {
            isRefreshing = true
        }
        actionError = nil
        defer { isRefreshing = false }

        do {
            let fetched = try await session.run { try await $0.analyzeEquity(ticker: ticker, ai: true) }
            loadState = .loaded(fetched)
        } catch is CancellationError {
            // Keep existing loaded state if cancelled during dismissal; if we never loaded, surface retry.
            if loadState.insight == nil {
                loadState = .failed("Request was cancelled. Try again.")
            }
        } catch {
            let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
            if loadState.insight == nil {
                loadState = .failed(message)
            } else {
                actionError = message
            }
        }
    }

    private func updateCurrentValue(using insight: EquityInsight) {
        guard !isSaving else { return }

        if session.investorProfileStanding == .missing || session.investorProfileStanding == .expired {
            dismiss()
            coordinator.requireInvestorProfile(session: session) {}
            return
        }

        let today = CalendarDay.today()
        let input = CreateValuationInput(
            value: insight.roundedClose,
            valuedAt: today,
            note: "Market close (\(insight.ticker) · \(insight.signal.label))"
        )

        actionError = nil
        didUpdateValue = false
        isSaving = true

        Task {
            defer { isSaving = false }
            do {
                _ = try await session.run {
                    try await $0.addValuation(assetId: asset.id, input)
                }
                NotificationCenter.default.post(name: .holdingsDidChange, object: nil)
                didUpdateValue = true
                savedCount += 1
            } catch {
                actionError = (error as? APIError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
