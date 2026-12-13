import SwiftUI
import PersonalFinancialKit

/// Add or edit an expense — the React app's dialog, tuned for entering it on
/// the spot: amount focused with the decimal pad, one tap for the category, today
/// preselected, last category and currency remembered.
struct ExpenseEditorView: View {
    let model: ExpensesModel
    let editing: Expense?

    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lastCategory") private var lastCategory = ExpenseCategory.groceries.rawValue
    @AppStorage("lastCurrency") private var lastCurrency = ""

    @State private var draft = ExpenseDraft(currency: "USD", category: .groceries)
    @State private var errors: [ExpenseDraft.Field: String] = [:]
    @State private var serverError: String?
    @State private var isSaving = false
    @State private var confirmDelete = false
    @State private var saved = 0
    @FocusState private var amountFocused: Bool

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let serverError { ErrorBanner(message: serverError) }
                    amountField
                    categoryGrid
                    detailsFields
                    if editing != nil { deleteButton }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editing == nil ? "Add an expense" : "Edit expense")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving { ProgressView() } else {
                        Button(editing == nil ? "Add" : "Save", action: save).fontWeight(.semibold)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: save) { Text(editing == nil ? "Add expense" : "Save changes") }
                    .buttonStyle(BrandButtonStyle())
                    .accessibilityIdentifier("editor.save")
                    .disabled(isSaving)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                    .background(.bar)
            }
            .confirmationDialog("Delete this expense?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive, action: delete)
            }
            .sensoryFeedback(.success, trigger: saved)
            .interactiveDismissDisabled(isSaving)
        }
        .onAppear(perform: start)
    }

    // MARK: - Sections

    private var amountField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Amount").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                TextField("0.00", text: $draft.amountText)
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .keyboard(.decimal)
                    .focused($amountFocused)
                    .monospacedDigit()
                    .accessibilityLabel("Amount")
                    .accessibilityIdentifier("editor.amount")
                Menu {
                    Picker("Currency", selection: $draft.currency) {
                        ForEach(supportedCurrencies, id: \.self) { Text($0).tag($0) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(draft.currency).font(.headline)
                        Image(systemName: "chevron.up.chevron.down").font(.caption)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Color(.secondarySystemFill), in: Capsule())
                }
                .accessibilityLabel("Currency, \(draft.currency)")
                .accessibilityIdentifier("editor.currency")
            }
            if let error = errors[.amount] { fieldError(error) }
        }
    }

    private var categoryGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(ExpenseCategory.allCases) { category in
                    let selected = draft.category == category
                    Button {
                        draft.category = category
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: category.symbol).font(.system(size: 20))
                            Text(category.label).font(.caption2.weight(.medium)).lineLimit(2).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .foregroundStyle(selected ? Color.brand : Color.primary)
                        .background(selected ? Color.brand.opacity(0.12) : Color.secondarySystemBackground,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(selected ? Color.brand : Color.clear, lineWidth: 1.5)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(category.label)
                    .accessibilityIdentifier("category.\(category.rawValue)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    private var detailsFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        detailRowLabel("Date", systemImage: "calendar")
                        Spacer()
                        DatePicker(
                            "Date",
                            selection: $draft.date,
                            in: ...Date(),
                            displayedComponents: .date
                        )
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .tint(.brand)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)

                    Divider()
                        .padding(.leading, 44)

                    HStack(spacing: 8) {
                        detailRowLabel("Time", systemImage: "clock")
                        Spacer()
                        if draft.includeTime {
                            DatePicker(
                                "Time",
                                selection: $draft.time,
                                displayedComponents: .hourAndMinute
                            )
                            .labelsHidden()
                            .datePickerStyle(.compact)
                            .tint(.brand)
                            .transition(.opacity.combined(with: .scale(scale: 0.95)))

                            Button {
                                withAnimation(.snappy(duration: 0.2)) {
                                    draft.includeTime = false
                                }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 18))
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 28, height: 28)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove time")
                        } else {
                            Button {
                                withAnimation(.snappy(duration: 0.2)) {
                                    draft.includeTime = true
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "plus")
                                        .font(.caption.weight(.semibold))
                                    Text("Add time")
                                        .font(.subheadline.weight(.medium))
                                }
                                .foregroundStyle(Color.brand)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.brand.opacity(0.12), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .transition(.opacity.combined(with: .scale(scale: 0.95)))
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)
                }
                .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(errors[.date] == nil ? Color.clear : Color.red.opacity(0.65), lineWidth: 1)
                }
                .onChange(of: draft.date) { _, _ in errors[.date] = nil }

                if let error = errors[.date] { fieldError(error) }
            }

            VStack(alignment: .leading, spacing: 6) {
                TextField("Description (optional) — e.g. Weekly groceries", text: $draft.description)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)
                    .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .submitLabel(.done)
                    .onSubmit(save)
                    .accessibilityIdentifier("editor.description")
                if let error = errors[.description] { fieldError(error) }
            }
        }
    }

    private func detailRowLabel(_ title: String, systemImage: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 20, alignment: .center)
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
        }
        .accessibilityHidden(true)
    }

    private var deleteButton: some View {
        Button(role: .destructive) { confirmDelete = true } label: {
            Label("Delete expense", systemImage: "trash").frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .tint(.red)
        .padding(.top, 8)
    }

    private func fieldError(_ text: String) -> some View {
        Text(text).font(.caption.weight(.medium)).foregroundStyle(.red)
    }

    // MARK: - Actions

    private func start() {
        if let editing {
            draft = ExpenseDraft(expense: editing)
            serverError = SyncService.shared.pendingItem(forExpenseId: editing.id)?.rejection
        } else {
            let currency = supportedCurrencies.contains(lastCurrency) ? lastCurrency : session.preferences.baseCurrency
            // Browsing a past month: default to its last day (like the web app).
            let date = model.isCurrentMonth ? Date() : (CalendarDay.date(from: model.month.lastDay) ?? Date())
            draft = ExpenseDraft(
                currency: currency,
                category: ExpenseCategory(rawValue: lastCategory) ?? .groceries,
                date: date,
                includeTime: model.isCurrentMonth,
                time: Date()
            )
            amountFocused = true
        }
    }

    private func save() {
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
                    try await model.save(input, editing: editing)
                    if editing == nil {
                        lastCategory = input.category.rawValue
                        lastCurrency = input.currency
                    }
                    saved += 1
                    dismiss()
                } catch {
                    serverError = (error as? APIError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }

    private func delete() {
        guard let editing else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await model.delete(editing)
                dismiss()
            } catch {
                serverError = (error as? APIError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
