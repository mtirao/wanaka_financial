import SwiftUI
import PersonalFinancialKit

struct CreateAssetSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    let kind: AssetKind

    @State private var draft: CreateAssetDraft
    @State private var errors: [CreateAssetDraft.Field: String] = [:]
    @State private var serverError: String?
    @State private var isSaving = false
    @State private var saved = 0
    @FocusState private var focusedField: FocusField?

    private enum FocusField: Hashable {
        case name, quantity, value, notes
    }

    init(kind: AssetKind) {
        self.kind = kind
        _draft = State(initialValue: CreateAssetDraft(kind: kind))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        introHeader
                        Button("Cancel") { dismiss() }
                    }
                    if let serverError {
                        ErrorBanner(message: serverError)
                    }

                    valueAndDateCard

                    SheetField(draft.category == .equity ? "Ticker / name" : "Name", error: errors[.name]) {
                        TextField(
                            "",
                            text: $draft.name,
                            prompt: Text(draft.category == .equity ? "e.g. AAPL, BBVA.MC, YPFD.BA" : kind.namePlaceholder)
                        )
                            .textFieldStyle(.plain)
                            .focused($focusedField, equals: .name)
                            .submitLabel(.next)
                            .onSubmit { focusedField = .value }
                    }
                    .onChange(of: draft.name) { _, _ in errors[.name] = nil }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Category")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        AssetCategoryGrid(kind: kind, selection: $draft.category)
                        if let e = errors[.category] {
                            FieldErrorText(e)
                        }
                    }
                    .onChange(of: draft.category) { _, _ in
                        errors[.category] = nil
                        errors[.quantity] = nil
                    }

                    if kind == .asset && draft.category == .equity {
                        SheetField("Shares held", trailing: "Optional", error: errors[.quantity]) {
                            TextField("", text: $draft.quantityText, prompt: Text("e.g. 10 or 2.5"))
                                .textFieldStyle(.plain)
                                .monospacedDigit()
                                .keyboard(.decimal)
                                .focused($focusedField, equals: .quantity)
                        }
                        .onChange(of: draft.quantityText) { _, _ in errors[.quantity] = nil }
                    }

                    SheetField("Notes", trailing: "Optional", error: errors[.notes]) {
                        TextField("", text: $draft.notes, prompt: Text(kind.notesPlaceholder), axis: .vertical)
                            .textFieldStyle(.plain)
                            .lineLimit(2...4)
                            .focused($focusedField, equals: .notes)
                    }
                    .onChange(of: draft.notes) { _, _ in errors[.notes] = nil }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Add \(kind == .asset ? "an" : "a") \(kind.singular)")
            .inlineNavigationTitle()
            /*.toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Add", action: save)
                            .fontWeight(.semibold)
                    }
                }
            }*/
            .safeAreaInset(edge: .bottom) {
                SheetBottomActionBar(
                    title: "Add \(kind.singular)",
                    savingTitle: "Saving…",
                    isSaving: isSaving,
                    action: save
                )
            }
            .sensoryFeedback(.success, trigger: saved)
            .interactiveDismissDisabled(isSaving)
            .onAppear {
                if supportedCurrencies.contains(session.preferences.baseCurrency) {
                    draft.currency = session.preferences.baseCurrency
                }
                if draft.name.isEmpty {
                    focusedField = .name
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, idealWidth: 520, minHeight: 560, idealHeight: 620)
        #endif
    }

    private var introHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: draft.category.symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(Color.brand)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 42, height: 42)
                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)

            Text(kind.createDescription)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var valueAndDateCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Current \(kind.valueNoun)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)

                HStack(alignment: .center, spacing: 12) {
                    TextField("0.00", text: $draft.valueText)
                        .font(.system(size: 38, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .textFieldStyle(.plain)
                        .keyboard(.decimal)
                        .focused($focusedField, equals: .value)
                        .accessibilityLabel("Current \(kind.valueNoun)")
                        .onChange(of: draft.valueText) { _, _ in errors[.value] = nil }

                    CurrencyMenuPicker(currency: $draft.currency)
                }

                if let e = errors[.value] {
                    FieldErrorText(e)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                DatePicker(
                    selection: $draft.valuedAt,
                    in: ...Date(),
                    displayedComponents: .date
                ) {
                    Label("\(kind.capitalizedValueNoun) as of", systemImage: "calendar")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .tint(.brand)
                .onChange(of: draft.valuedAt) { _, _ in errors[.valuedAt] = nil }

                if let e = errors[.valuedAt] {
                    FieldErrorText(e)
                }
            }
        }
        .padding(16)
        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    errors[.value] != nil || errors[.valuedAt] != nil
                        ? Color.red.opacity(0.65)
                        : Color.primary.opacity(0.06),
                    lineWidth: 1
                )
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
                    _ = try await session.run { try await $0.createAsset(input) }
                    NotificationCenter.default.post(name: .holdingsDidChange, object: nil)
                    saved += 1
                    dismiss()
                } catch {
                    serverError = (error as? APIError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }
}

struct EditAssetSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    let asset: Asset

    @State private var draft: UpdateAssetDraft
    @State private var errors: [UpdateAssetDraft.Field: String] = [:]
    @State private var serverError: String?
    @State private var isSaving = false
    @State private var saved = 0

    init(asset: Asset) {
        self.asset = asset
        _draft = State(initialValue: UpdateAssetDraft(asset: asset))
    }

    private var displayName: String {
        let trimmed = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? asset.name : trimmed
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    identityCard

                    if let serverError {
                        ErrorBanner(message: serverError)
                    }

                    SheetField(draft.category == .equity ? "Ticker / name" : "Name", error: errors[.name]) {
                        TextField(
                            "",
                            text: $draft.name,
                            prompt: Text(draft.category == .equity ? "e.g. AAPL, BBVA.MC, YPFD.BA" : asset.kind.namePlaceholder)
                        )
                            .textFieldStyle(.plain)
                            .submitLabel(.done)
                            .onSubmit(save)
                    }
                    .onChange(of: draft.name) { _, _ in errors[.name] = nil }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Category")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        AssetCategoryGrid(kind: asset.kind, selection: $draft.category)
                        if let e = errors[.category] {
                            FieldErrorText(e)
                        }
                    }
                    .onChange(of: draft.category) { _, _ in
                        errors[.category] = nil
                        errors[.quantity] = nil
                    }

                    if asset.kind == .asset && draft.category == .equity {
                        SheetField("Shares held", trailing: "Optional", error: errors[.quantity]) {
                            TextField("", text: $draft.quantityText, prompt: Text("e.g. 10 or 2.5"))
                                .textFieldStyle(.plain)
                                .monospacedDigit()
                                .keyboard(.decimal)
                        }
                        .onChange(of: draft.quantityText) { _, _ in errors[.quantity] = nil }
                    }

                    SheetField("Notes", trailing: "Optional", error: errors[.notes]) {
                        TextField("", text: $draft.notes, prompt: Text(asset.kind.notesPlaceholder), axis: .vertical)
                            .textFieldStyle(.plain)
                            .lineLimit(2...4)
                    }
                    .onChange(of: draft.notes) { _, _ in errors[.notes] = nil }

                    HStack(spacing: 10) {
                        Image(systemName: "lock.fill")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text("Currency is locked to \(asset.currency) because \(asset.kind.valueNoun) history is recorded in it.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Edit \(asset.kind.singular)")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save", action: save)
                            .fontWeight(.semibold)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                SheetBottomActionBar(
                    title: "Save changes",
                    savingTitle: "Saving…",
                    isSaving: isSaving,
                    action: save
                )
            }
            .sensoryFeedback(.success, trigger: saved)
            .interactiveDismissDisabled(isSaving)
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 500, idealHeight: 560)
        #endif
    }

    private var identityCard: some View {
        HStack(spacing: 14) {
            AssetCategoryIcon(category: draft.category, size: .large)
            VStack(alignment: .leading, spacing: 3) {
                Text(displayName)
                    .font(.headline)
                    .lineLimit(1)
                Text("\(draft.category.label) · \(asset.totalCurrentValue.money(asset.currency))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                    _ = try await session.run { try await $0.updateAsset(id: asset.id, input) }
                    NotificationCenter.default.post(name: .holdingsDidChange, object: nil)
                    saved += 1
                    dismiss()
                } catch {
                    serverError = (error as? APIError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }
}

struct AddValuationSheet: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss

    let asset: Asset

    @State private var draft = ValuationDraft()
    @State private var errors: [ValuationDraft.Field: String] = [:]
    @State private var serverError: String?
    @State private var isSaving = false
    @State private var saved = 0
    @FocusState private var valueFocused: Bool

    private var parsedPreviewValue: Decimal? {
        guard let parsed = ExpenseDraft.parseAmount(draft.valueText), parsed >= 0 else {
            return nil
        }
        return parsed
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    assetSummaryCard

                    if let serverError {
                        ErrorBanner(message: serverError)
                    }

                    newValueCard

                    VStack(alignment: .leading, spacing: 6) {
                        DatePicker(
                            selection: $draft.valuedAt,
                            in: ...Date(),
                            displayedComponents: .date
                        ) {
                            Label("\(asset.kind.capitalizedValueNoun) as of", systemImage: "calendar")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        .tint(.brand)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(errors[.valuedAt] == nil ? Color.clear : Color.red.opacity(0.65), lineWidth: 1)
                        }
                        .onChange(of: draft.valuedAt) { _, _ in errors[.valuedAt] = nil }

                        if let e = errors[.valuedAt] {
                            FieldErrorText(e)
                        }
                    }

                    SheetField("Note", trailing: "Optional", error: errors[.note]) {
                        TextField("", text: $draft.note, prompt: Text(asset.kind.valuationNotePlaceholder), axis: .vertical)
                            .textFieldStyle(.plain)
                            .lineLimit(2...3)
                    }
                    .onChange(of: draft.note) { _, _ in errors[.note] = nil }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Update \(asset.kind.valueNoun)")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save", action: save)
                            .fontWeight(.semibold)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                SheetBottomActionBar(
                    title: "Save \(asset.kind.valueNoun)",
                    savingTitle: "Saving…",
                    isSaving: isSaving,
                    action: save
                )
            }
            .sensoryFeedback(.success, trigger: saved)
            .interactiveDismissDisabled(isSaving)
            .onAppear { valueFocused = true }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 460, idealHeight: 520)
        #endif
    }

    private var assetSummaryCard: some View {
        HStack(spacing: 12) {
            AssetCategoryIcon(category: asset.category, size: .medium)
            VStack(alignment: .leading, spacing: 2) {
                Text(asset.name)
                    .font(.headline)
                    .lineLimit(1)
                Text(
                    asset.category == .equity && asset.quantity != nil
                    ? "Current price per share · \(asset.currentValueDate.mediumDate)"
                    : "Current \(asset.kind.valueNoun) · \(asset.currentValueDate.mediumDate)"
                )
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(asset.currentValue.money(asset.currency))
                .font(.headline)
                .monospacedDigit()
        }
        .padding(14)
        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var newValueCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(
                asset.category == .equity && asset.quantity != nil
                ? "New price per share"
                : "New \(asset.kind.valueNoun)"
            )
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            HStack(alignment: .center, spacing: 12) {
                TextField("0.00", text: $draft.valueText)
                    .font(.system(size: 40, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .textFieldStyle(.plain)
                    .keyboard(.decimal)
                    .focused($valueFocused)
                    .accessibilityLabel("New \(asset.kind.valueNoun)")
                    .onChange(of: draft.valueText) { _, _ in errors[.value] = nil }

                Text(asset.currency)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color(.secondarySystemFill), in: Capsule())
            }

            Divider()

            if let parsedPreviewValue {
                HStack(spacing: 8) {
                    Text("Change from current")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    ChangeBadge(
                        current: parsedPreviewValue,
                        previous: asset.currentValue,
                        currency: asset.currency,
                        showAmount: true,
                        positiveIsGood: asset.kind == .asset
                    )
                }
            } else {
                Text("Record the \(asset.kind.valueNoun) on a given date. Earlier entries stay in the history.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let e = errors[.value] {
                FieldErrorText(e)
            }
        }
        .padding(16)
        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(errors[.value] == nil ? Color.primary.opacity(0.06) : Color.red.opacity(0.65), lineWidth: 1)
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
                    _ = try await session.run { try await $0.addValuation(assetId: asset.id, input) }
                    NotificationCenter.default.post(name: .holdingsDidChange, object: nil)
                    saved += 1
                    dismiss()
                } catch {
                    serverError = (error as? APIError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Shared Sheet Components

private struct SheetField<Content: View>: View {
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
                FieldErrorText(error)
            }
        }
    }
}

private struct AssetCategoryGrid: View {
    let kind: AssetKind
    @Binding var selection: AssetCategory

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8), count: kind == .asset ? 4 : 3)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(AssetCategory.cases(for: kind)) { category in
                let selected = selection == category
                Button {
                    selection = category
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: category.symbol)
                            .font(.system(size: 19, weight: .medium))
                        Text(category.label)
                            .font(.caption2.weight(.medium))
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.9)
                    }
                    .frame(maxWidth: .infinity, minHeight: 66)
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
                .accessibilityLabel(category.label)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .animation(.snappy(duration: 0.2), value: selection)
    }
}

private struct CurrencyMenuPicker: View {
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
                    .font(.headline.weight(.semibold))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemFill), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Currency, \(currency)")
    }
}

private struct SheetBottomActionBar: View {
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

private struct FieldErrorText: View {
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

#Preview("Add Asset") {
    CreateAssetSheet(kind: .asset)
        .environment(SessionStore())
}

#Preview("Edit Debt") {
    EditAssetSheet(
        asset: Asset(
            id: "1",
            kind: .liability,
            name: "Home Mortgage",
            category: .mortgage,
            currency: "USD",
            notes: "3.5% fixed",
            currentValue: 245_000,
            currentValueDate: "2026-12-01",
            previousValue: 246_200,
            createdAt: "2025-01-01T00:00:00Z",
            updatedAt: "2026-12-01T00:00:00Z"
        )
    )
    .environment(SessionStore())
}

#Preview("Update Valuation") {
    AddValuationSheet(
        asset: Asset(
            id: "2",
            kind: .asset,
            name: "Index ETF Portfolio",
            category: .equity,
            currency: "USD",
            notes: nil,
            currentValue: 48_500,
            currentValueDate: "2026-11-15",
            previousValue: 46_000,
            createdAt: "2025-01-01T00:00:00Z",
            updatedAt: "2026-11-15T00:00:00Z"
        )
    )
    .environment(SessionStore())
}
