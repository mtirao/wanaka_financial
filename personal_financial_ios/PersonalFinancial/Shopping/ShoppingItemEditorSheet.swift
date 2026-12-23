import PersonalFinancialKit
import SwiftUI

struct ShoppingItemEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let model: ShoppingModel
    let listId: String
    let currency: String
    var editing: ShoppingListItem?
    var onSaved: () -> Void

    @State private var productId: String
    @State private var unit: PricingUnit
    @State private var quantityText: String
    @State private var unitPriceText: String
    @State private var totalPriceText: String
    @State private var purchased: Bool
    @State private var notes: String
    @State private var showingNewProduct = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var productError: String?
    @State private var quantityError: String?
    @State private var saved = 0
    @FocusState private var focusedField: FocusField?

    private enum FocusField: Hashable {
        case quantity, unitPrice, totalPrice, notes
    }

    private let unitColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    init(
        model: ShoppingModel,
        listId: String,
        currency: String,
        editing: ShoppingListItem? = nil,
        onSaved: @escaping () -> Void
    ) {
        self.model = model
        self.listId = listId
        self.currency = currency
        self.editing = editing
        self.onSaved = onSaved
        let initialProd = editing?.product ?? model.products.first
        _productId = State(initialValue: initialProd?.id ?? "")
        _unit = State(initialValue: editing?.unit ?? initialProd?.defaultUnit ?? .unit)
        _quantityText = State(initialValue: editing.map { "\($0.quantity)" } ?? "1")
        _unitPriceText = State(initialValue: editing?.unitPrice.map { "\($0)" } ?? "")
        _totalPriceText = State(initialValue: editing?.totalPrice.map { "\($0)" } ?? "")
        _purchased = State(initialValue: editing?.purchased ?? false)
        _notes = State(initialValue: editing?.notes ?? "")
    }

    private var selectedProduct: Product? {
        editing?.product ?? model.products.first { $0.id == productId }
    }

    private var identitySubtitle: String {
        let qtyText: String
        if let qty = ShoppingPricing.parseDecimal(quantityText), qty > 0 {
            qtyText = ShoppingPricing.formatQuantity(qty, unit: unit)
        } else {
            qtyText = unit.label
        }
        if let prodSubtitle = selectedProduct?.subtitle {
            return "\(prodSubtitle) · \(qtyText)"
        }
        return qtyText
    }

    private var identityBadgeText: String {
        if let total = ShoppingPricing.parseDecimal(totalPriceText) {
            return total.money(currency)
        }
        return unit.shortLabel
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    headerCard

                    if let errorMessage {
                        ErrorBanner(message: errorMessage)
                    }

                    if editing == nil {
                        productCard
                    }

                    pricingUnitSection

                    quantityAndPricingCard

                    ShoppingSheetField("Notes", trailing: "Optional", error: nil) {
                        TextField("", text: $notes, prompt: Text("Optional note (e.g. on sale, organic)"), axis: .vertical)
                            .textFieldStyle(.plain)
                            .lineLimit(2...4)
                            .focused($focusedField, equals: .notes)
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editing == nil ? "Add Item" : "Edit Item")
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
                    title: editing == nil ? "Add item" : "Save changes",
                    savingTitle: "Saving…",
                    isSaving: isSaving
                ) {
                    Task { await save() }
                }
            }
            .sheet(isPresented: $showingNewProduct) {
                ProductEditorSheet(model: model) { created in
                    productId = created.id
                    unit = created.defaultUnit
                    productError = nil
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
        if let editing {
            ShoppingSheetIdentityCard(
                symbol: unit.isWeight ? "scalemass.fill" : "cart.fill",
                title: editing.product.name,
                subtitle: identitySubtitle
            ) {
                Text(identityBadgeText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.brand)
                    .monospacedDigit()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.brand.opacity(0.12), in: Capsule())
            }
        } else {
            ShoppingSheetIntroHeader(
                symbol: "cart.fill",
                description: "Pick a product, set quantity or weight, and optionally record the price you paid."
            )
        }
    }

    private var productCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Product")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 0) {
                if model.products.isEmpty {
                    HStack(spacing: 12) {
                        Image(systemName: "tag")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 38, height: 38)
                            .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("No products saved yet")
                                .font(.subheadline.weight(.medium))
                            Text("Add a product to add it to this list.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 8)

                        Button {
                            showingNewProduct = true
                        } label: {
                            Label("Add product", systemImage: "plus")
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
                        Picker("Product", selection: $productId) {
                            ForEach(model.products) { product in
                                let label = product.subtitle.map { "\(product.name) (\($0))" } ?? product.name
                                Text(label).tag(product.id)
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "tag.fill")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(Color.brand)
                                .frame(width: 36, height: 36)
                                .background(Color.brand.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(selectedProduct?.name ?? "Select a product")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(selectedProduct == nil ? .secondary : .primary)
                                    .lineLimit(1)
                                if let product = selectedProduct {
                                    let detailText = product.subtitle.map { "\($0) · \(product.defaultUnit.shortLabel)" }
                                        ?? "Default unit: \(product.defaultUnit.label)"
                                    Text(detailText)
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
                    .onChange(of: productId) { _, newId in
                        productError = nil
                        if let found = model.products.first(where: { $0.id == newId }) {
                            unit = found.defaultUnit
                        }
                    }

                    Divider()
                        .padding(.leading, 62)

                    Button {
                        showingNewProduct = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                                .font(.subheadline)
                            Text("Add new product")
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
                        productError == nil ? Color.primary.opacity(0.06) : Color.red.opacity(0.65),
                        lineWidth: 1
                    )
            }

            if let productError {
                ShoppingFieldErrorText(productError)
            }
        }
    }

    private var pricingUnitSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pricing unit")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: unitColumns, spacing: 8) {
                ForEach(PricingUnit.allCases) { item in
                    let selected = unit == item
                    Button {
                        unit = item
                    } label: {
                        VStack(spacing: 4) {
                            HStack(spacing: 4) {
                                Image(systemName: item.isWeight ? "scalemass" : "cube.box")
                                    .font(.system(size: 13, weight: .semibold))
                                Text(item.shortLabel)
                                    .font(.subheadline.weight(.semibold))
                            }
                            Text(unitSubtitle(for: item))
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
                    .accessibilityLabel(item.label)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .animation(.snappy(duration: 0.2), value: unit)
        }
    }

    private var quantityAndPricingCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Quantity & Pricing (\(currency))")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Price optional")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    detailRowLabel(
                        unit.isWeight ? "Weight (\(unit.shortLabel))" : "Quantity",
                        systemImage: unit.isWeight ? "scalemass" : "number"
                    )
                    Spacer()
                    TextField("1", text: $quantityText)
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .keyboard(.decimal)
                        .focused($focusedField, equals: .quantity)
                        .frame(maxWidth: 140)
                        .onChange(of: quantityText) { _, newVal in
                            quantityError = nil
                            guard focusedField == .quantity else { return }
                            if let q = ShoppingPricing.parseDecimal(newVal), q > 0,
                               let up = ShoppingPricing.parseDecimal(unitPriceText)
                            {
                                totalPriceText = "\(ShoppingPricing.totalPrice(quantity: q, unitPrice: up))"
                            }
                        }
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 48)

                Divider()
                    .padding(.leading, 44)

                HStack(spacing: 12) {
                    detailRowLabel("Price / \(unit.shortLabel)", systemImage: "tag")
                    Spacer()
                    TextField("0.00", text: $unitPriceText)
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .keyboard(.decimal)
                        .focused($focusedField, equals: .unitPrice)
                        .frame(maxWidth: 140)
                        .onChange(of: unitPriceText) { _, newVal in
                            guard focusedField == .unitPrice else { return }
                            if newVal.trimmingCharacters(in: .whitespaces).isEmpty {
                                return
                            }
                            if let q = ShoppingPricing.parseDecimal(quantityText), q > 0,
                               let up = ShoppingPricing.parseDecimal(newVal)
                            {
                                totalPriceText = "\(ShoppingPricing.totalPrice(quantity: q, unitPrice: up))"
                            }
                        }
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 48)

                Divider()
                    .padding(.leading, 44)

                HStack(spacing: 12) {
                    detailRowLabel("Total paid", systemImage: "dollarsign.circle")
                    Spacer()
                    TextField("0.00", text: $totalPriceText)
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .keyboard(.decimal)
                        .focused($focusedField, equals: .totalPrice)
                        .frame(maxWidth: 140)
                        .onChange(of: totalPriceText) { _, newVal in
                            guard focusedField == .totalPrice else { return }
                            if let q = ShoppingPricing.parseDecimal(quantityText), q > 0,
                               let tp = ShoppingPricing.parseDecimal(newVal),
                               let up = ShoppingPricing.unitPrice(quantity: q, totalPrice: tp)
                            {
                                unitPriceText = "\(up)"
                            }
                        }
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 48)

                Divider()
                    .padding(.leading, 44)

                Toggle(isOn: $purchased) {
                    detailRowLabel(
                        "Purchased",
                        systemImage: purchased ? "checkmark.circle.fill" : "circle"
                    )
                }
                .tint(.brand)
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
            }
            .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        quantityError == nil ? Color.primary.opacity(0.06) : Color.red.opacity(0.65),
                        lineWidth: 1
                    )
            }

            if let quantityError {
                ShoppingFieldErrorText(quantityError)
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
        if editing == nil && productId.isEmpty {
            productError = "Select or add a product first."
            return
        }
        guard let qty = ShoppingPricing.parseDecimal(quantityText), qty > 0 else {
            quantityError = "Enter a quantity or weight greater than 0."
            focusedField = .quantity
            return
        }

        productError = nil
        quantityError = nil
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let up = ShoppingPricing.parseDecimal(unitPriceText)
        let tp = ShoppingPricing.parseDecimal(totalPriceText)
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let noteVal = trimmedNotes.isEmpty ? nil : trimmedNotes
        let markPurchased = editing == nil ? (purchased || up != nil || tp != nil) : purchased

        do {
            if let editing {
                _ = try await model.updateItem(
                    listId: listId,
                    itemId: editing.id,
                    UpdateShoppingItemInput(
                        unit: unit,
                        quantity: qty,
                        unitPrice: up,
                        totalPrice: tp,
                        purchased: markPurchased,
                        notes: noteVal
                    )
                )
            } else {
                _ = try await model.addItem(
                    listId: listId,
                    CreateShoppingItemInput(
                        productId: productId,
                        unit: unit,
                        quantity: qty,
                        unitPrice: up,
                        totalPrice: tp,
                        purchased: markPurchased,
                        notes: noteVal
                    )
                )
            }
            saved += 1
            onSaved()
            dismiss()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}
