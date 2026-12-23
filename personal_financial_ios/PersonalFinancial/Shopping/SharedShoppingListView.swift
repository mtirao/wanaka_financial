import PersonalFinancialKit
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Owner Share Sheet

struct ShoppingListShareSheet: View {
    @Environment(\.dismiss) private var dismiss

    let model: ShoppingModel
    let listId: String
    let listTitle: String

    @State private var shareInfo: ShoppingListShareInfo?
    @State private var isLoading = false
    @State private var isRevoking = false
    @State private var errorMessage: String?
    @State private var copied = false
    @State private var confirmingRevoke = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SheetIntroHeader(
                        symbol: "square.and.arrow.up",
                        description: "Share this list with anyone — even if they don't have a Wanaka account. Recipients can only mark items as bought and update prices."
                    )

                    if let errorMessage {
                        ErrorBanner(message: errorMessage)
                    }

                    if isLoading {
                        HStack {
                            Spacer()
                            ProgressView("Creating share link…")
                            Spacer()
                        }
                        .padding(.vertical, 24)
                    } else if let shareInfo, let shareURL = URL(string: shareInfo.shareUrl) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Shareable link")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)

                            HStack(spacing: 10) {
                                Text(shareInfo.shareUrl)
                                    .font(.footnote.monospaced())
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Button {
                                    copyToClipboard(shareInfo.shareUrl)
                                    copied = true
                                    Task {
                                        try? await Task.sleep(for: .seconds(1.8))
                                        copied = false
                                    }
                                } label: {
                                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Color.brand)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(Color.brand.opacity(0.12), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(14)
                            .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
                            }
                        }

                        ShareLink(item: shareURL, subject: Text(listTitle), message: Text("Here's our shopping list for \(listTitle):")) {
                            Label("Share link…", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(BrandButtonStyle())

                        VStack(alignment: .leading, spacing: 6) {
                            Text("What recipients can do")
                                .font(.subheadline.weight(.semibold))
                            Text("• Mark items as bought or unbought and update prices\n• Changes sync live while the list is open\n• Opens in the Wanaka iOS / Android app if installed\n• Cannot add, delete, or edit list details")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                        Button(role: .destructive) {
                            confirmingRevoke = true
                        } label: {
                            HStack(spacing: 6) {
                                if isRevoking {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "link.badge.minus")
                                }
                                Text(isRevoking ? "Revoking…" : "Stop sharing this list")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .tint(.red)
                        .disabled(isRevoking)
                    }
                }
                .padding(20)
            }
            .navigationTitle("Share List")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog(
                "Stop sharing this list?",
                isPresented: $confirmingRevoke,
                titleVisibility: .visible
            ) {
                Button("Stop sharing", role: .destructive) {
                    Task { await revoke() }
                }
            } message: {
                Text("Anyone with the previous link will immediately lose access.")
            }
            .task { await loadOrCreateShare() }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 460, idealHeight: 520)
        #endif
    }

    private func loadOrCreateShare() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            shareInfo = try await model.shareList(id: listId)
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func revoke() async {
        isRevoking = true
        errorMessage = nil
        defer { isRevoking = false }
        do {
            try await model.revokeShare(id: listId)
            dismiss()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func copyToClipboard(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

// MARK: - Recipient Shared List Sheet (works signed in OR signed out)

struct SharedShoppingListSheet: View {
    @Environment(\.dismiss) private var dismiss

    let token: String

    @State private var list: SharedShoppingList?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var editingPriceItem: SharedShoppingItem?

    private var api: BFFAPI {
        BFFAPI(client: APIClient(baseURL: AppConfig.serverURL))
    }

    var body: some View {
        NavigationStack {
            Group {
                if let list {
                    content(list)
                } else if let errorMessage {
                    VStack(spacing: 14) {
                        ContentUnavailableView {
                            Label("Link unavailable", systemImage: "link.badge.minus")
                        } description: {
                            Text(errorMessage)
                        } actions: {
                            Button("Try again") { Task { await load() } }
                        }
                    }
                    .padding()
                } else {
                    ProgressView("Loading shared list…")
                }
            }
            .navigationTitle(list?.displayTitle ?? "Shared List")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .trailingAction) {
                    Button {
                        Task { await load() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(isLoading)
                }
            }
            .task(id: token) { await load() }
            .sheet(item: $editingPriceItem) { item in
                if let list {
                    SharedItemPriceSheet(
                        token: token,
                        currency: list.currency,
                        item: item
                    ) {
                        Task { await load() }
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 500, idealWidth: 560, minHeight: 540, idealHeight: 640)
        #endif
    }

    @ViewBuilder
    private func content(_ list: SharedShoppingList) -> some View {
        let unchecked = list.items.filter { !$0.purchased }
        let purchased = list.items.filter { $0.purchased }
        let progress = list.itemCount > 0 ? Double(list.purchasedCount) / Double(list.itemCount) : 0

        List {
            if let errorMessage {
                Section { ErrorBanner(message: errorMessage) }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label(list.store.name, systemImage: "storefront")
                            .font(.headline)
                        Spacer()
                        Text(list.status == .completed ? "Completed" : "Shared")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .foregroundStyle(list.status == .completed ? Color.brand : Color.brandSky)
                            .background(
                                (list.status == .completed ? Color.brand : Color.brandSky).opacity(0.14),
                                in: Capsule()
                            )
                    }

                    if let address = list.store.address, !address.isEmpty {
                        Label(address, systemImage: "mappin.and.ellipse")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("\(list.shoppingDate.mediumDate) · \(list.purchasedCount)/\(list.itemCount) bought")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(list.totalAmount.money(list.currency))
                            .font(.headline)
                            .monospacedDigit()
                    }

                    ProgressView(value: progress)
                        .tint(.brand)

                    Text(
                        list.status == .open
                            ? "Shared access: tap to mark items bought or update prices."
                            : "This shopping list has been completed and is read-only."
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            if !unchecked.isEmpty {
                Section("To buy (\(unchecked.count))") {
                    ForEach(unchecked) { item in
                        itemRow(item, currency: list.currency, editable: list.status == .open)
                    }
                }
            }

            if !purchased.isEmpty {
                Section("Bought (\(purchased.count))") {
                    ForEach(purchased) { item in
                        itemRow(item, currency: list.currency, editable: list.status == .open)
                    }
                }
            }

            if list.items.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No items yet", systemImage: "cart")
                    } description: {
                        Text("This shared list doesn't have any items yet.")
                    }
                }
            }
        }
        .insetGroupedList()
        .refreshable { await load() }
    }

    @ViewBuilder
    private func itemRow(_ item: SharedShoppingItem, currency: String, editable: Bool) -> some View {
        HStack(spacing: 12) {
            Button {
                guard editable else { return }
                Task { await togglePurchased(item) }
            } label: {
                Image(systemName: item.purchased ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.purchased ? Color.brand : .secondary)
            }
            .buttonStyle(.plain)
            .disabled(!editable)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.product.name)
                    .font(.body.weight(.medium))
                    .strikethrough(item.purchased, color: .secondary)
                    .foregroundStyle(item.purchased ? .secondary : .primary)
                let qtyText = ShoppingPricing.formatQuantity(item.quantity, unit: item.unit)
                let detail = item.product.subtitle.map { "\($0) · \(qtyText)" } ?? qtyText
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                if let total = item.effectiveTotal {
                    Text(total.money(currency))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                } else {
                    Text("—")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                }
                if let up = item.unitPrice {
                    Text("\(up.money(currency))/\(item.unit.shortLabel)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }

            if editable {
                Button("Price") {
                    editingPriceItem = item
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.brand)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.brand.opacity(0.12), in: Capsule())
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 2)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            list = try await api.sharedShoppingList(token: token)
            errorMessage = nil
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func togglePurchased(_ item: SharedShoppingItem) async {
        do {
            _ = try await api.updateSharedShoppingItem(
                token: token,
                itemId: item.id,
                purchased: !item.purchased
            )
            await load()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// MARK: - Restricted Recipient Price Sheet

private struct SharedItemPriceSheet: View {
    @Environment(\.dismiss) private var dismiss

    let token: String
    let currency: String
    let item: SharedShoppingItem
    let onSaved: () -> Void

    @State private var unitPriceText: String
    @State private var totalPriceText: String
    @State private var purchased: Bool
    @State private var isSaving = false
    @State private var errorMessage: String?

    init(token: String, currency: String, item: SharedShoppingItem, onSaved: @escaping () -> Void) {
        self.token = token
        self.currency = currency
        self.item = item
        self.onSaved = onSaved
        _unitPriceText = State(initialValue: item.unitPrice.map { "\($0)" } ?? "")
        _totalPriceText = State(initialValue: item.totalPrice.map { "\($0)" } ?? "")
        _purchased = State(initialValue: item.purchased)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SheetIdentityCard(
                        symbol: "tag.fill",
                        title: item.product.name,
                        subtitle: "\(ShoppingPricing.formatQuantity(item.quantity, unit: item.unit)) · \(currency)"
                    )

                    if let errorMessage {
                        ErrorBanner(message: errorMessage)
                    }

                    SheetField("Unit price (\(currency) / \(item.unit.shortLabel))", trailing: "Optional") {
                        TextField("0.00", text: $unitPriceText)
                            .textFieldStyle(.plain)
                            .monospacedDigit()
                            .keyboard(.decimal)
                    }
                    .onChange(of: unitPriceText) { _, newValue in
                        if let up = ShoppingPricing.parseDecimal(newValue), up >= 0 {
                            totalPriceText = "\(ShoppingPricing.totalPrice(quantity: item.quantity, unitPrice: up))"
                        }
                    }

                    SheetField("Total price (\(currency))", trailing: "Optional") {
                        TextField("0.00", text: $totalPriceText)
                            .textFieldStyle(.plain)
                            .monospacedDigit()
                            .keyboard(.decimal)
                    }
                    .onChange(of: totalPriceText) { _, newValue in
                        if let tp = ShoppingPricing.parseDecimal(newValue), tp >= 0,
                           let up = ShoppingPricing.unitPrice(quantity: item.quantity, totalPrice: tp) {
                            unitPriceText = "\(up)"
                        }
                    }

                    Toggle(isOn: $purchased) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Mark as bought")
                                .font(.subheadline.weight(.medium))
                            Text("Check this item off the shared list.")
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
            .navigationTitle("Update Price")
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
                        Button("Save") { Task { await save() } }
                            .fontWeight(.semibold)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                SheetBottomActionBar(
                    title: "Save price",
                    savingTitle: "Saving…",
                    isSaving: isSaving
                ) {
                    Task { await save() }
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
        #if os(macOS)
        .frame(minWidth: 440, idealWidth: 460, minHeight: 460, idealHeight: 500)
        #endif
    }

    private func save() async {
        let trimmedUnit = unitPriceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTotal = totalPriceText.trimmingCharacters(in: .whitespacesAndNewlines)

        let parsedUnit: Decimal?
        if trimmedUnit.isEmpty {
            parsedUnit = nil
        } else if let v = ShoppingPricing.parseDecimal(trimmedUnit), v >= 0 {
            parsedUnit = v
        } else {
            errorMessage = "Enter a valid non-negative unit price."
            return
        }

        let parsedTotal: Decimal?
        if trimmedTotal.isEmpty {
            parsedTotal = nil
        } else if let v = ShoppingPricing.parseDecimal(trimmedTotal), v >= 0 {
            parsedTotal = v
        } else {
            errorMessage = "Enter a valid non-negative total price."
            return
        }

        isSaving = true
        errorMessage = nil
        defer { isSaving = false }
        do {
            let api = BFFAPI(client: APIClient(baseURL: AppConfig.serverURL))
            _ = try await api.updateSharedShoppingItem(
                token: token,
                itemId: item.id,
                purchased: purchased,
                unitPrice: .some(parsedUnit),
                totalPrice: .some(parsedTotal)
            )
            onSaved()
            dismiss()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}
