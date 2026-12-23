import SwiftUI
import PersonalFinancialKit

struct GoalEditorSheet: View {
    let model: NudgesModel
    let existingGoal: NudgeGoal?
    let fallbackCurrency: String

    @Environment(\.dismiss) private var dismiss
    @State private var draft = NudgeGoalDraft()
    @State private var errors: [NudgeGoalDraft.Field: String] = [:]
    @State private var serverError: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let existingGoal {
                        SheetIdentityCard(
                            symbol: "target",
                            title: draft.goalName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? existingGoal.goalName
                                : draft.goalName,
                            subtitle: "North Star savings goal · \(draft.currency)"
                        )
                    } else {
                        SheetIntroHeader(
                            symbol: "target",
                            description: "Connect preventive spending nudges to a concrete savings milestone you care about."
                        )
                    }

                    if let serverError { ErrorBanner(message: serverError) }

                    SheetField("Savings goal", error: errors[.goalName]) {
                        TextField("", text: $draft.goalName, prompt: Text("e.g. Trip to Japan, Emergency fund"))
                            .textFieldStyle(.plain)
                    }
                    .onChange(of: draft.goalName) { _, _ in errors[.goalName] = nil }

                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Target amount")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                            HStack(alignment: .center, spacing: 12) {
                                TextField("3000", text: $draft.targetText)
                                    .font(.system(size: 32, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .textFieldStyle(.plain)
                                    .keyboard(.decimal)
                                    .onChange(of: draft.targetText) { _, _ in errors[.targetAmount] = nil }

                                SheetCurrencyPicker(currency: $draft.currency)
                            }
                            if let e = errors[.targetAmount] { SheetFieldErrorText(e) }
                        }

                        Divider()

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Current progress")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("Optional")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            TextField("0", text: $draft.currentText)
                                .font(.title3.weight(.semibold))
                                .monospacedDigit()
                                .textFieldStyle(.plain)
                                .keyboard(.decimal)
                                .onChange(of: draft.currentText) { _, _ in errors[.currentAmount] = nil }
                            if let e = errors[.currentAmount] { SheetFieldErrorText(e) }
                        }
                    }
                    .padding(16)
                    .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                errors[.targetAmount] != nil || errors[.currentAmount] != nil
                                    ? Color.red.opacity(0.65)
                                    : Color.primary.opacity(0.06),
                                lineWidth: 1
                            )
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Monitored impulsive categories")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text("Essential expenses stay excluded unless selected here.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(ExpenseCategory.allCases) { category in
                                let selected = draft.targetCategories.contains(category)
                                Button {
                                    if selected {
                                        draft.targetCategories.remove(category)
                                    } else {
                                        draft.targetCategories.insert(category)
                                    }
                                    errors[.targetCategories] = nil
                                } label: {
                                    VStack(spacing: 5) {
                                        Image(systemName: category.symbol).font(.system(size: 18))
                                        Text(category.label)
                                            .font(.caption2.weight(.medium))
                                            .lineLimit(2)
                                            .multilineTextAlignment(.center)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 60)
                                    .foregroundStyle(selected ? Color.brand : Color.primary)
                                    .background(
                                        selected ? Color.brand.opacity(0.12) : Color.secondarySystemBackground,
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    )
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(selected ? Color.brand : Color.clear, lineWidth: 1.5)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        if let e = errors[.targetCategories] { SheetFieldErrorText(e) }
                    }

                    Toggle(isOn: $draft.notificationsEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Arm weekly preventive alerts")
                                .font(.subheadline.weight(.medium))
                            Text("Get notified before habitual spending spikes.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(.brand)
                    .padding(14)
                    .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(existingGoal == nil ? "Set savings goal" : "Goal & nudge settings")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(model.isSavingGoal)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if model.isSavingGoal {
                        ProgressView()
                    } else {
                        Button("Save", action: save)
                            .fontWeight(.semibold)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                SheetBottomActionBar(
                    title: existingGoal == nil ? "Save goal" : "Save changes",
                    savingTitle: "Saving…",
                    isSaving: model.isSavingGoal,
                    action: save
                )
            }
            .interactiveDismissDisabled(model.isSavingGoal)
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 560, idealHeight: 640)
        #endif
        .onAppear {
            if let existingGoal {
                draft = NudgeGoalDraft(goal: existingGoal)
            } else {
                draft = NudgeGoalDraft(currency: fallbackCurrency)
            }
        }
    }

    private func save() {
        serverError = nil
        switch draft.validate() {
        case .failure(let validation):
            errors = validation.fields
        case .success(let input):
            errors = [:]
            Task {
                if await model.saveGoal(input) {
                    dismiss()
                } else {
                    serverError = model.actionError
                }
            }
        }
    }
}
