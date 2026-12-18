import SwiftUI
import PersonalFinancialKit

struct InvestorProfileView: View {
    @Environment(SessionStore.self) private var session
    @Environment(NavigationCoordinator.self) private var coordinator

    @State private var isLoading = false
    @State private var loadError: String?
    @State private var showingAssessment = false

    private var profile: InvestorProfile? { session.investorProfile }
    private var standing: InvestorProfileStanding { session.investorProfileStanding }

    var body: some View {
        List {
            Section {
                Text("How much investment risk suits you, and how to split your money.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    .listRowBackground(Color.clear)
            }

            if isLoading && !session.investorProfileLoaded {
                Section {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            } else if let loadError, !session.investorProfileLoaded {
                Section {
                    Label(loadError, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    Button("Try again") { Task { await refresh() } }
                }
            } else if let profile {
                reviewStatusSection(profile)
                riskProfileSection(profile)
                allocationSection(profile)
                answersSection(profile)

                Section {
                    let assessed = InvestorProfilePolicy.formatReviewDate(profile.updatedAt)
                    Label("Last assessed \(assessed). This is general guidance based on your answers, not personal financial advice.", systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ContentUnavailableView {
                        Label("Discover your investor profile", systemImage: "chart.pie")
                    } description: {
                        Text("Answer eight quick questions about your finances and your comfort with risk to get a risk profile and a suggested asset allocation. It’s required before you add assets, debts or expenses, and you’ll review it once a year.")
                    } actions: {
                        Button("Take the assessment") {
                            showingAssessment = true
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.brand)
                    }
                    .listRowBackground(Color.clear)
                }

                Section {
                    Label("Investor profile results and suggested allocations are general informational guidance, not personal financial, investment, or tax advice.", systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .insetGroupedList()
        .navigationTitle("Investor profile")
        .toolbar {
            ToolbarItem(placement: .trailingAction) {
                HStack(spacing: 12) {
                    if profile != nil {
                        Button {
                            showingAssessment = true
                        } label: {
                            Label("Retake", systemImage: "arrow.counterclockwise")
                        }
                        .accessibilityLabel("Retake assessment")
                    }
                    AccountMenu()
                }
            }
        }
        .refreshable { await refresh() }
        .task {
            if !session.investorProfileLoaded {
                await refresh()
            }
            consumeOpenAssessmentRequest()
        }
        .onChange(of: coordinator.openAssessmentOnInvesting) {
            consumeOpenAssessmentRequest()
        }
        .sheet(isPresented: $showingAssessment) {
            AssessmentSheet(profile: profile)
        }
    }

    private func consumeOpenAssessmentRequest() {
        if coordinator.openAssessmentOnInvesting {
            coordinator.openAssessmentOnInvesting = false
            showingAssessment = true
        }
    }

    private func refresh() async {
        isLoading = true
        defer { isLoading = false }
        do {
            _ = try await session.refreshInvestorProfile()
            loadError = nil
        } catch {
            loadError = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    @ViewBuilder
    private func reviewStatusSection(_ profile: InvestorProfile) -> some View {
        let due = InvestorProfilePolicy.formatReviewDate(profile.reviewDueAt)
        Section {
            if standing == .expired {
                VStack(alignment: .leading, spacing: 10) {
                    Label {
                        Text("Your yearly review was due on \(due). Until you retake the assessment you can still see and delete your information, but not add or change it.")
                            .font(.subheadline)
                    } icon: {
                        Image(systemName: "exclamationmark.shield.fill")
                            .foregroundStyle(.orange)
                    }
                    Button("Review now") {
                        showingAssessment = true
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                }
                .padding(.vertical, 4)
            } else {
                Label {
                    Text(
                        standing == .dueSoon
                        ? "Your yearly review is due on \(due) (within \(InvestorProfilePolicy.reviewReminderDays) days). Retake the assessment before then to keep adding information."
                        : "Up to date. Your investor profile is reviewed once a year; next review by \(due)."
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: standing == .dueSoon ? "calendar.badge.clock" : "checkmark.shield.fill")
                        .foregroundStyle(standing == .dueSoon ? .orange : Color.brand)
                }
            }
        }
    }

    private func riskProfileSection(_ profile: InvestorProfile) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                Text("Your risk profile")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    #if os(iOS)
                    Text(profile.riskTier.label)
                        .font(.system(.title, design: .rounded, weight: .bold))
                    #endif
                    #if os(macOS)
                    Text(profile.riskTier.label)
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    #endif
                    Text("Score \(profile.riskScore) / 100")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Text(profile.riskTier.description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                TierMeter(score: profile.riskScore, currentTier: profile.riskTier)

                Divider()

                Text("How it was scored")
                    .font(.subheadline.weight(.semibold))

                scoreRow(label: "Financial capacity", hint: "What you can afford", value: profile.capacityScore)
                scoreRow(label: "Risk tolerance", hint: "What you’re comfortable with", value: profile.toleranceScore)

                Text(profile.scoringNote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
        }
    }

    private func scoreRow(label: String, hint: String, value: Int) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(label)
                    .font(.subheadline.weight(.medium))
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(value)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.brand.opacity(0.15))
                    Capsule().fill(Color.brand)
                        .frame(width: max(geo.size.width * CGFloat(value) / 100.0, value > 0 ? 4 : 0))
                }
            }
            .frame(height: 8)
        }
    }

    private func allocationSection(_ profile: InvestorProfile) -> some View {
        Section {
            ForEach(profile.targetAllocation.rankedRows) { row in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.label)
                                .font(.subheadline.weight(.medium))
                            Text(row.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(row.pct)%")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color(.secondarySystemFill))
                            Capsule().fill(Color.brand)
                                .frame(width: geo.size.width * CGFloat(row.pct) / 100.0)
                        }
                    }
                    .frame(height: 8)
                }
                .padding(.vertical, 3)
            }
        } header: {
            Text("Target allocation")
        } footer: {
            Text("A suggested split for a \(profile.riskTier.label.lowercased()) investor.")
        }
    }

    private func answersSection(_ profile: InvestorProfile) -> some View {
        let cap = profile.capacity
        let tol = profile.tolerance
        return Section("Your answers") {
            answerRow(icon: "calendar.badge.clock", label: "Investment horizon", value: plural(cap.timeHorizonYears, "year"))
            answerRow(icon: "lifepreserver", label: "Emergency fund", value: plural(cap.emergencyFundMonths, "month"))
            answerRow(icon: "banknote", label: "Amount to invest", value: cap.investableAmount.money(cap.currency))
            answerRow(icon: "arrow.triangle.2.circlepath", label: "Added every month", value: cap.monthlyContribution.money(cap.currency))
            answerRow(icon: "graduationcap", label: "Experience", value: tol.experienceLevel.label)
            answerRow(icon: "waveform.path.ecg", label: "After a 20% drop", value: tol.marketDropReaction.label)
            answerRow(icon: "chart.line.downtrend.xyaxis", label: "Largest acceptable loss", value: "\(tol.maxAcceptableLossPct)% a year")
            answerRow(icon: "leaf", label: "Sustainable (ESG)", value: tol.esgPreference ? "Preferred" : "No preference")
        }
    }

    private func answerRow(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.trailing)
        }
    }

    private func plural(_ n: Int, _ unit: String) -> String {
        "\(n) \(unit)\(n == 1 ? "" : "s")"
    }
}

private struct TierMeter: View {
    let score: Int
    let currentTier: RiskTier

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.brand.opacity(0.15))
                    Capsule().fill(Color.brand)
                        .frame(width: max(geo.size.width * CGFloat(score) / 100.0, score > 0 ? 6 : 0))
                    ForEach([20, 40, 60, 80], id: \.self) { mark in
                        Rectangle()
                            .fill(Color.secondarySystemBackground)
                            .frame(width: 2)
                            .offset(x: geo.size.width * CGFloat(mark) / 100.0 - 1)
                    }
                }
            }
            .frame(height: 12)
            .clipShape(Capsule())

            HStack(spacing: 0) {
                ForEach(RiskTier.allCases) { tier in
                    Text(tier.label)
                        .font(.caption2.weight(tier == currentTier ? .bold : .regular))
                        .foregroundStyle(tier == currentTier ? .primary : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Risk score \(score) of 100, \(currentTier.label)")
    }
}
