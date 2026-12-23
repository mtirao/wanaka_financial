import PersonalFinancialKit
import SwiftUI

struct ProductEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let model: ShoppingModel
    var editing: Product?
    var onSaved: ((Product) -> Void)?

    @State private var name: String
    @State private var brand: String
    @State private var presentation: String
    @State private var defaultUnit: PricingUnit
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var nameError: String?
    @State private var confirmingDelete = false
    @State private var saved = 0
    @FocusState private var focusedField: FocusField?

    private enum FocusField: Hashable {
        case name, brand, presentation
    }

    private let unitColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    init(model: ShoppingModel, editing: Product? = nil, onSaved: ((Product) -> Void)? = nil) {
        self.model = model
        self.editing = editing
        self.onSaved = onSaved
        _name = State(initialValue: editing?.name ?? "")
        _brand = State(initialValue: editing?.brand ?? "")
        _presentation = State(initialValue: editing?.presentation ?? "")
        _defaultUnit = State(initialValue: editing?.defaultUnit ?? .unit)
    }

    private var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? (editing?.name ?? "Product") : trimmed
    }

    private var identitySubtitle: String {
        let parts = [brand, presentation]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? defaultUnit.label : parts.joined(separator: " · ")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    headerCard

                    if let errorMessage {
                        ErrorBanner(message: errorMessage)
                    }

                    ShoppingSheetField("Product name", error: nameError) {
                        TextField("", text: $name, prompt: Text("e.g. Apples, Whole Milk"))
                            .textFieldStyle(.plain)
                            .focused($focusedField, equals: .name)
                            .submitLabel(.next)
                            .onSubmit { focusedField = .brand }
                    }
                    .onChange(of: name) { _, _ in nameError = nil }

                    ShoppingSheetField("Brand / Provider", trailing: "Optional", error: nil) {
                        TextField("", text: $brand, prompt: Text("e.g. Organic Valley, Kirkland"))
                            .textFieldStyle(.plain)
                            .focused($focusedField, equals: .brand)
                            .submitLabel(.next)
                            .onSubmit { focusedField = .presentation }
                    }

                    ShoppingSheetField("Presentation", trailing: "Optional", error: nil) {
                        TextField("", text: $presentation, prompt: Text("e.g. 1L carton, Bulk"))
                            .textFieldStyle(.plain)
                            .focused($focusedField, equals: .presentation)
                            .submitLabel(.done)
                    }

                    pricingUnitSection

                    if editing != nil {
                        deleteButton
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editing == nil ? "New Product" : "Edit Product")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button(editing == nil ? "Add" : "Save") {
                            Task { await save() }
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                ShoppingSheetBottomActionBar(
                    title: editing == nil ? "Add product" : "Save changes",
                    savingTitle: "Saving…",
                    isSaving: isSaving
                ) {
                    Task { await save() }
                }
            }
            .confirmationDialog("Delete this product?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { Task { await remove() } }
            } message: {
                Text("Products used in shopping lists cannot be deleted.")
            }
            .sensoryFeedback(.success, trigger: saved)
            .interactiveDismissDisabled(isSaving)
            .onAppear {
                if editing == nil && name.isEmpty {
                    focusedField = .name
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 540, idealHeight: 620)
        #endif
    }

    // MARK: - Sections

    @ViewBuilder
    private var headerCard: some View {
        if editing != nil {
            ShoppingSheetIdentityCard(
                symbol: "tag.fill",
                title: displayName,
                subtitle: identitySubtitle
            ) {
                Text(defaultUnit.shortLabel)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.brand)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.brand.opacity(0.12), in: Capsule())
            }
        } else {
            ShoppingSheetIntroHeader(
                symbol: "tag.fill",
                description: "Create a product to reuse across shopping lists and compare normalized prices across stores."
            )
        }
    }

    private var pricingUnitSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Default pricing unit")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: unitColumns, spacing: 8) {
                ForEach(PricingUnit.allCases) { unit in
                    let selected = defaultUnit == unit
                    Button {
                        defaultUnit = unit
                    } label: {
                        VStack(spacing: 4) {
                            HStack(spacing: 4) {
                                Image(systemName: unit.isWeight ? "scalemass" : "cube.box")
                                    .font(.system(size: 13, weight: .semibold))
                                Text(unit.shortLabel)
                                    .font(.subheadline.weight(.semibold))
                            }
                            Text(unitSubtitle(for: unit))
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(selected ? Color.brand : .secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .padding(.horizontal, 6)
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
                    .accessibilityLabel(unit.label)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .animation(.snappy(duration: 0.2), value: defaultUnit)

            HStack(spacing: 10) {
                Image(systemName: "scalemass")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("Pick a weight unit (kg, g, lb, oz) for fruits, meat, vegetables, or cheese so prices normalize cleanly across stores.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            confirmingDelete = true
        } label: {
            Label("Delete product", systemImage: "trash")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .tint(.red)
        .disabled(isSaving)
        .padding(.top, 4)
    }

    private func unitSubtitle(for unit: PricingUnit) -> String {
        switch unit {
        case .unit: "Each"
        case .kg: "Kilogram"
        case .g: "Gram"
        case .lb: "Pound"
        case .oz: "Ounce"
        }
    }

    // MARK: - Actions

    private func save() async {
        guard !isSaving else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            nameError = "Enter a product name."
            focusedField = .name
            return
        }

        nameError = nil
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let trimmedBrand = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPres = presentation.trimmingCharacters(in: .whitespacesAndNewlines)
        let input = ProductInput(
            name: trimmedName,
            brand: trimmedBrand.isEmpty ? nil : trimmedBrand,
            presentation: trimmedPres.isEmpty ? nil : trimmedPres,
            defaultUnit: defaultUnit
        )
        do {
            let savedProduct: Product
            if let editing {
                savedProduct = try await model.updateProduct(id: editing.id, input)
            } else {
                savedProduct = try await model.createProduct(input)
            }
            saved += 1
            onSaved?(savedProduct)
            dismiss()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func remove() async {
        guard let editing else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            try await model.deleteProduct(id: editing.id)
            dismiss()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}

