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
                    if let serverError { ErrorBanner(message: serverError) }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack{
                            Text("Savings goal").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                            Spacer()
                            Button("Cancel") { dismiss() }
                        }
                        TextField("e.g. Trip to Japan, Emergency fund", text: $draft.goalName)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 46)
                            .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        if let e = errors[.goalName] { fieldError(e) }
                    }

                    
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Target amount").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        HStack(alignment: .center, spacing: 12) {
                            TextField("3000", text: $draft.targetText)
                                .keyboard(.decimal)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 46)
                                .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            Picker("Currency", selection: $draft.currency) {
                                ForEach(supportedCurrencies, id: \.self) { Text($0).tag($0) }
                            }.labelsHidden()
                        }
                        if let e = errors[.targetAmount] { fieldError(e) }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Current progress").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                        TextField("0", text: $draft.currentText)
                            .keyboard(.decimal)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 46)
                            .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        if let e = errors[.currentAmount] { fieldError(e) }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Monitored impulsive categories").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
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
                        if let e = errors[.targetCategories] { fieldError(e) }
                    }

                    Toggle("Arm weekly preventive alerts", isOn: $draft.notificationsEnabled)
                        .tint(.brand)
                }
                .padding(20)
            }
            .navigationTitle(existingGoal == nil ? "Set savings goal" : "Goal & nudge settings")
            .inlineNavigationTitle()
            .safeAreaInset(edge: .bottom) {
                Button(action: save) { Text(existingGoal == nil ? "Save goal" : "Save changes") }
                    .buttonStyle(BrandButtonStyle())
                    .disabled(model.isSavingGoal)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .background(.bar)
            }
        }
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

    private func fieldError(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.red)
    }
}
