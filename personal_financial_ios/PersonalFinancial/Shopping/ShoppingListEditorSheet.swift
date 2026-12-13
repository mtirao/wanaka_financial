import PersonalFinancialKit
import SwiftUI

struct ShoppingListEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let model: ShoppingModel
    var editing: ShoppingListDetail?
    var onSaved: ((ShoppingListDetail) -> Void)?

    @State private var storeId: String
    @State private var title: String
    @State private var date: Date
    @State private var currency: String
    @State private var category: ExpenseCategory
    @State private var notes: String
    @State private var showingNewStore = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var storeError: String?
    @State private var saved = 0
    @FocusState private var focusedField: FocusField?

    private enum FocusField: Hashable {
        case title, notes
    }

    private let categoryColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    init(model: ShoppingModel, editing: ShoppingListDetail? = nil, onSaved: ((ShoppingListDetail) -> Void)? = nil) {
        self.model = model
        self.editing = editing
        self.onSaved = onSaved
        _storeId = State(initialValue: editing?.store.id ?? model.stores.first?.id ?? "")
        _title = State(initialValue: editing?.title ?? "")
        _date = State(initialValue: editing.flatMap { CalendarDay.date(from: $0.shoppingDate) } ?? Date())
        _currency = State(initialValue: editing?.currency ?? model.baseCurrency)
        _category = State(initialValue: editing?.category ?? .groceries)
        _notes = State(initialValue: editing?.notes ?? "")
    }

    private var selectedStore: Store? {
        model.stores.first { $0.id == storeId } ?? (editing?.store.id == storeId ? editing?.store : nil)
    }

    private var liveDisplayTitle: String {
        let storeName = selectedStore?.name ?? editing?.store.name ?? "Shopping List"
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedTitle.isEmpty ? storeName : "\(storeName) — \(trimmedTitle)"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        headerCard
                        Button("Cancel") { dismiss() }
                    }

                    if let errorMessage {
                        ErrorBanner(message: errorMessage)
                    }

                    storeCard

                    ShoppingSheetField("Title", trailing: "Optional", error: nil) {
                        TextField("", text: $title, prompt: Text("e.g. Weekly groceries"))
                            .textFieldStyle(.plain)
                            .focused($focusedField, equals: .title)
                            .submitLabel(.next)
                            .onSubmit { focusedField = .notes }
                    }

                    dateAndCurrencyCard

                    categoryGrid

                    ShoppingSheetField("Notes", trailing: "Optional", error: nil) {
                        TextField("", text: $notes, prompt: Text("Store reminders, coupons, or trip notes"), axis: .vertical)
                            .textFieldStyle(.plain)
                            .lineLimit(2...4)
                            .focused($focusedField, equals: .notes)
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editing == nil ? "New Shopping List" : "Edit List")
            .inlineNavigationTitle()
            .safeAreaInset(edge: .bottom) {
                ShoppingSheetBottomActionBar(
                    title: editing == nil ? "Create shopping list" : "Save changes",
                    savingTitle: "Saving…",
                    isSaving: isSaving
                ) {
                    Task { await save() }
                }
            }
            .sheet(isPresented: $showingNewStore) {
                StoreEditorSheet(model: model) { created in
                    storeId = created.id
                    storeError = nil
                }
            }
            .sensoryFeedback(.success, trigger: saved)
            .interactiveDismissDisabled(isSaving)
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 540, idealHeight: 620)
        #endif
    }

    // MARK: - Sections

    @ViewBuilder
    private var headerCard: some View {
        if editing != nil {
            let formattedDate = CalendarDay.string(from: date).mediumDate
            ShoppingSheetIdentityCard(
                symbol: category.symbol,
                title: liveDisplayTitle,
                subtitle: "\(formattedDate) · \(category.label) · \(currency)"
            )
        } else {
            ShoppingSheetIntroHeader(
                symbol: category.symbol,
                description: "Plan a store run. Check off items as you shop to log the expense and track price history."
            )
        }
    }

    private var storeCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Store")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 0) {
                if model.stores.isEmpty {
                    HStack(spacing: 12) {
                        Image(systemName: "storefront")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 38, height: 38)
                            .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("No stores saved yet")
                                .font(.subheadline.weight(.medium))
                            Text("Add a store to start this list.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 8)

                        Button {
                            showingNewStore = true
                        } label: {
                            Label("Add store", systemImage: "plus")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.brand)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Color.brand.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(14)
                } else {
                    Menu {
                        Picker("Store", selection: $storeId) {
                            ForEach(model.stores) { store in
                                Text(store.name).tag(store.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "storefront.fill")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Color.brand)
                                .frame(width: 36, height: 36)
                                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(selectedStore?.name ?? "Select a store")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(selectedStore == nil ? .secondary : .primary)
                                    .lineLimit(1)
                                if let addr = selectedStore?.address, !addr.isEmpty {
                                    Text(addr)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }

                            Spacer(minLength: 8)

                            Image(systemName: "chevron.up.chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(Color(.secondarySystemFill), in: Capsule())
                        }
                        .padding(14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onChange(of: storeId) { _, _ in storeError = nil }

                    Divider()
                        .padding(.leading, 62)

                    Button {
                        showingNewStore = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                                .font(.subheadline)
                            Text("Add new store")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                        }
                        .foregroundStyle(Color.brand)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        storeError == nil ? Color.primary.opacity(0.06) : Color.red.opacity(0.65),
                        lineWidth: 1
                    )
            }

            if let storeError {
                ShoppingFieldErrorText(storeError)
            }
        }
    }

    private var dateAndCurrencyCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                detailRowLabel("Date", systemImage: "calendar")
                Spacer()
                DatePicker("Date", selection: $date, displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .tint(.brand)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)

            Divider()
                .padding(.leading, 44)

            HStack(spacing: 12) {
                detailRowLabel("Currency", systemImage: "dollarsign.circle")
                Spacer()
                ShoppingCurrencyMenuPicker(currency: $currency)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
        }
        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
        }
    }

    private var categoryGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Expense category")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: categoryColumns, spacing: 8) {
                ForEach(ExpenseCategory.allCases) { item in
                    let selected = category == item
                    Button {
                        category = item
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 19, weight: .medium))
                            Text(item.label)
                                .font(.caption2.weight(.medium))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                                .minimumScaleFactor(0.9)
                        }
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .padding(.horizontal, 4)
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
                    .accessibilityLabel(item.label)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .animation(.snappy(duration: 0.2), value: category)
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

    // MARK: - Actions

    private func save() async {
        guard !isSaving else { return }
        guard !storeId.isEmpty else {
            storeError = "Select or add a store first."
            return
        }

        storeError = nil
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let isoDate = CalendarDay.string(from: date)
        do {
            let savedList: ShoppingListDetail
            if let editing {
                savedList = try await model.updateList(
                    id: editing.id,
                    UpdateShoppingListInput(
                        storeId: storeId,
                        title: trimmedTitle.isEmpty ? nil : trimmedTitle,
                        shoppingDate: isoDate,
                        currency: currency,
                        category: category,
                        notes: trimmedNotes.isEmpty ? nil : trimmedNotes
                    )
                )
            } else {
                savedList = try await model.createList(
                    CreateShoppingListInput(
                        storeId: storeId,
                        title: trimmedTitle.isEmpty ? nil : trimmedTitle,
                        shoppingDate: isoDate,
                        currency: currency,
                        category: category,
                        notes: trimmedNotes.isEmpty ? nil : trimmedNotes
                    )
                )
            }
            saved += 1
            onSaved?(savedList)
            dismiss()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// MARK: - Shared Shopping Sheet Components

struct ShoppingSheetIntroHeader: View {
    let symbol: String
    let description: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Color.brand)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 42, height: 42)
                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)

            Text(description)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct ShoppingSheetIdentityCard<Trailing: View>: View {
    let symbol: String
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: () -> Trailing

    init(
        symbol: String,
        title: String,
        subtitle: String,
        @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }
    ) {
        self.symbol = symbol
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(Color.brand)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 52, height: 52)
                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)

            trailing()
        }
        .padding(14)
        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct ShoppingSheetField<Content: View>: View {
    let label: String
    var trailing: String? = nil
    let error: String?
    @ViewBuilder let content: () -> Content

    init(
        _ label: String,
        trailing: String? = nil,
        error: String?,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.label = label
        self.trailing = trailing
        self.error = error
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                if let trailing {
                    Spacer()
                    Text(trailing)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            content()
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(minHeight: 46)
                .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(error == nil ? Color.clear : Color.red.opacity(0.65), lineWidth: 1)
                }

            if let error {
                ShoppingFieldErrorText(error)
            }
        }
    }
}

struct ShoppingCurrencyMenuPicker: View {
    @Binding var currency: String

    var body: some View {
        Menu {
            Picker("Currency", selection: $currency) {
                ForEach(supportedCurrencies, id: \.self) { code in
                    Text(code).tag(code)
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(currency)
                    .font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(.secondarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Currency, \(currency)")
    }
}

struct ShoppingSheetBottomActionBar: View {
    let title: String
    let savingTitle: String
    let isSaving: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if isSaving {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(.white)
                    Text(savingTitle)
                }
            } else {
                Text(title)
            }
        }
        .buttonStyle(BrandButtonStyle())
        .disabled(isSaving)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(.bar)
    }
}

struct ShoppingFieldErrorText: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Label(text, systemImage: "exclamationmark.circle.fill")
            .font(.caption.weight(.medium))
            .foregroundStyle(.red)
    }
}

