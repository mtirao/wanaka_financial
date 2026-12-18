import SwiftUI
import PersonalFinancialKit

struct AssessmentSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    let profile: InvestorProfile?

    @State private var draft: AssessmentDraft
    @State private var errors: [AssessmentDraft.Field: String] = [:]
    @State private var serverError: String?
    @State private var isSaving = false

    init(profile: InvestorProfile?) {
        self.profile = profile
        if let profile {
            _draft = State(initialValue: AssessmentDraft(profile: profile))
        } else {
            _draft = State(initialValue: AssessmentDraft())
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Eight quick questions about your finances and how you feel about risk.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if let serverError {
                    Section {
                        ErrorBanner(message: serverError)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }

                Section("1. Your finances") {
                    numberField(
                        title: "Investment horizon (years)",
                        placeholder: "e.g. 15",
                        text: $draft.timeHorizonText,
                        keyboard: .number,
                        error: errors[.timeHorizonYears]
                    )
                    numberField(
                        title: "Emergency fund (months)",
                        placeholder: "Months of expenses saved",
                        text: $draft.emergencyFundText,
                        keyboard: .number,
                        error: errors[.emergencyFundMonths]
                    )
                    numberField(
                        title: "Amount to invest",
                        placeholder: "0.00",
                        text: $draft.investableAmountText,
                        keyboard: .decimal,
                        error: errors[.investableAmount]
                    )
                    numberField(
                        title: "Added every month",
                        placeholder: "0.00",
                        text: $draft.monthlyContributionText,
                        keyboard: .decimal,
                        error: errors[.monthlyContribution]
                    )
                    Picker("Currency", selection: $draft.currency) {
                        ForEach(supportedCurrencies, id: \.self) { Text($0).tag($0) }
                    }
                }

                Section("2. Your attitude to risk") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Investing experience")
                            .font(.subheadline.weight(.medium))
                        ForEach(ExperienceLevel.allCases) { level in
                            choiceCard(
                                title: level.label,
                                subtitle: level.description,
                                selected: draft.experienceLevel == level
                            ) {
                                draft.experienceLevel = level
                            }
                        }
                        if let e = errors[.experienceLevel] { fieldError(e) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("If your investments dropped 20% in a month, you would…")
                            .font(.subheadline.weight(.medium))
                        ForEach(MarketDropReaction.allCases) { reaction in
                            choiceCard(
                                title: reaction.label,
                                subtitle: reaction.description,
                                selected: draft.marketDropReaction == reaction
                            ) {
                                draft.marketDropReaction = reaction
                            }
                        }
                        if let e = errors[.marketDropReaction] { fieldError(e) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)

                    numberField(
                        title: "Largest yearly loss you could accept (%)",
                        placeholder: "e.g. 20",
                        text: $draft.maxAcceptableLossText,
                        keyboard: .number,
                        error: errors[.maxAcceptableLossPct]
                    )

                    Toggle(isOn: $draft.esgPreference) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Prefer sustainable (ESG) investments", systemImage: "leaf")
                                .font(.subheadline.weight(.medium))
                            Text("Environmental, social and governance criteria.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(.brand)
                }

                Section {
                    Label("This assessment generates general informational guidance based on your answers and does not constitute personal financial, investment, or tax advice.", systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(profile == nil ? "Investor profile assessment" : "Retake the assessment")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "Saving…" : (profile == nil ? "See my profile" : "Update my profile")) {
                        submit()
                    }
                    .disabled(isSaving)
                    .fontWeight(.semibold)
                }
            }
            .interactiveDismissDisabled(isSaving)
            .onAppear {
                if profile == nil && supportedCurrencies.contains(session.preferences.baseCurrency) {
                    draft.currency = session.preferences.baseCurrency
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, idealWidth: 560, maxWidth: 640, minHeight: 480, idealHeight: 580, maxHeight: 640)
        #endif
    }

    private func numberField(
        title: String,
        placeholder: String,
        text: Binding<String>,
        keyboard: KeyboardKind,
        error: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            #if os(macOS)
            TextField(title, text: text, prompt: Text(placeholder))
                .monospacedDigit()
            #else
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .keyboard(keyboard)
                .monospacedDigit()
            #endif
            if let error { fieldError(error) }
        }
    }

    private func choiceCard(title: String, subtitle: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.brand : .secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(
                selected ? Color.brand.opacity(0.12) : Color.secondarySystemBackground,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? Color.brand : Color.secondary.opacity(0.2), lineWidth: selected ? 1.5 : 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func fieldError(_ text: String) -> some View {
        Text(text).font(.caption.weight(.medium)).foregroundStyle(.red)
    }

    private func submit() {
        guard !isSaving else { return }
        switch draft.validate() {
        case .failure(let validation):
            errors = validation.fields
        case .success(let input):
            errors = [:]
            serverError = nil
            isSaving = true
            Task {
                defer { isSaving = false }
                do {
                    _ = try await session.assessInvestorProfile(input)
                    dismiss()
                } catch {
                    serverError = (error as? APIError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }
}
