import PersonalFinancialKit
import SwiftUI

struct ShoppingListDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SessionStore.self) private var session
    @Environment(NavigationCoordinator.self) private var coordinator

    let model: ShoppingModel
    let listId: String

    @State private var detail: ShoppingListDetail?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showingEditList = false
    @State private var itemEditor: ItemEditorTarget?
    @State private var showingDeleteDialog = false
    @State private var showingShareSheet = false
    @State private var isActing = false
    @State private var duplicatedListId: String?

    enum ItemEditorTarget: Identifiable {
        case add
        case edit(ShoppingListItem)
        var id: String {
            switch self {
            case .add: "add"
            case .edit(let item): item.id
            }
        }
    }

    var body: some View {
        Group {
            if let detail {
                listContent(detail)
            } else if let errorMessage {
                VStack(spacing: 12) {
                    ErrorBanner(message: errorMessage)
                    Button("Try again") { Task { await reload() } }
                }
                .padding()
            } else {
                ProgressView()
            }
        }
        .navigationTitle(detail?.displayTitle ?? "Shopping List")
        .inlineNavigationTitle()
        .toolbar {
            if detail != nil {
                ToolbarItemGroup(placement: .trailingAction) {
                    Button {
                        coordinator.requireInvestorProfile(session: session) {
                            itemEditor = .add
                        }
                    } label: {
                        Label("Add item", systemImage: "plus")
                    }
                    Button {
                        showingShareSheet = true
                    } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    Menu {
                        Button("Share list", systemImage: "square.and.arrow.up") {
                            showingShareSheet = true
                        }
                        Button("Edit list details", systemImage: "pencil") {
                            coordinator.requireInvestorProfile(session: session) {
                                showingEditList = true
                            }
                        }
                        Button("Duplicate list", systemImage: "doc.on.doc") {
                            coordinator.requireInvestorProfile(session: session) {
                                Task { await duplicate() }
                            }
                        }
                        if detail?.status == .completed {
                            Button("Reopen list", systemImage: "arrow.uturn.backward") {
                                coordinator.requireInvestorProfile(session: session) {
                                    Task { await reopen() }
                                }
                            }
                        }
                        Divider()
                        Button("Delete list", systemImage: "trash", role: .destructive) {
                            showingDeleteDialog = true
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .task(id: listId) { await reload() }
        .sheet(isPresented: $showingShareSheet) {
            if let detail {
                ShoppingListShareSheet(
                    model: model,
                    listId: detail.id,
                    listTitle: detail.displayTitle
                )
            }
        }
        .sheet(isPresented: $showingEditList) {
            if let detail {
                ShoppingListEditorSheet(model: model, editing: detail) { updated in
                    self.detail = updated
                }
            }
        }
        .sheet(item: $itemEditor) { target in
            if let detail {
                let editingItem: ShoppingListItem? = {
                    if case .edit(let item) = target { return item }
                    return nil
                }()
                ShoppingItemEditorSheet(
                    model: model,
                    listId: detail.id,
                    currency: detail.currency,
                    editing: editingItem
                ) {
                    Task { await reload() }
                }
            }
        }
        .navigationDestination(item: $duplicatedListId) { newId in
            ShoppingListDetailView(model: model, listId: newId)
        }
        .confirmationDialog("Delete shopping list?", isPresented: $showingDeleteDialog, titleVisibility: .visible) {
            if detail?.expenseId != nil {
                Button("Delete list & linked expense", role: .destructive) {
                    Task { await deleteList(deleteExpense: true) }
                }
                Button("Delete list only (keep expense)", role: .destructive) {
                    Task { await deleteList(deleteExpense: false) }
                }
            } else {
                Button("Delete list", role: .destructive) {
                    Task { await deleteList(deleteExpense: false) }
                }
            }
        }
    }

    @ViewBuilder
    private func listContent(_ detail: ShoppingListDetail) -> some View {
        let unchecked = detail.items.filter { !$0.purchased }
        let purchased = detail.items.filter { $0.purchased }

        List {
            if let errorMessage {
                Section { ErrorBanner(message: errorMessage) }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label(detail.store.name, systemImage: "storefront")
                            .font(.headline)
                        Spacer()
                        Text(detail.status == .completed ? "Completed" : "Open")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .foregroundStyle(detail.status == .completed ? Color.brand : Color.brandSky)
                            .background(
                                (detail.status == .completed ? Color.brand : Color.brandSky).opacity(0.14),
                                in: Capsule()
                            )
                    }
                    if let address = detail.store.address {
                        Label(address, systemImage: "mappin.and.ellipse")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 12) {
                        Text(detail.shoppingDate.mediumDate)
                        Text(detail.category.label)
                        Text("\(detail.purchasedCount)/\(detail.itemCount) bought")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)

                HStack {
                    Text("Purchased total")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(detail.totalAmount.money(detail.currency))
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                }
            }

            if detail.items.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No items yet", systemImage: "cart")
                    } description: {
                        Text("Tap + to add products with quantity or weight and actual store prices.")
                    } actions: {
                        Button("Add item") {
                            coordinator.requireInvestorProfile(session: session) {
                                itemEditor = .add
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.brand)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            } else {
                if !unchecked.isEmpty {
                    Section("To buy (\(unchecked.count))") {
                        ForEach(unchecked) { item in
                            itemRow(item, currency: detail.currency)
                        }
                    }
                }
                if !purchased.isEmpty {
                    Section("Purchased (\(purchased.count))") {
                        ForEach(purchased) { item in
                            itemRow(item, currency: detail.currency)
                        }
                    }
                }
            }

            if detail.status == .open {
                Section {
                    Button {
                        coordinator.requireInvestorProfile(session: session) {
                            Task { await complete() }
                        }
                    } label: {
                        if isActing {
                            ProgressView().tint(.white)
                        } else {
                            Label("Complete & Log Expense", systemImage: "checkmark.circle.fill")
                        }
                    }
                    .buttonStyle(BrandButtonStyle())
                    .disabled(detail.totalAmount <= 0 || isActing)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                } footer: {
                    if detail.totalAmount <= 0 {
                        Text("Check off at least one item with a price to complete this list and log the expense.")
                    }
                }
            } else if detail.expenseId != nil {
                Section {
                    Label("Logged automatically to Expenses (\(detail.shoppingDate.mediumDate)).", systemImage: "checkmark.seal.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color.brand)
                }
            }
        }
        .insetGroupedList()
        .refreshable { await reload() }
    }

    private func itemRow(_ item: ShoppingListItem, currency: String) -> some View {
        HStack(spacing: 12) {
            Button {
                coordinator.requireInvestorProfile(session: session) {
                    Task { await togglePurchased(item) }
                }
            } label: {
                Image(systemName: item.purchased ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.purchased ? Color.brand : .secondary)
            }
            .buttonStyle(.plain)

            Button {
                coordinator.requireInvestorProfile(session: session) {
                    itemEditor = .edit(item)
                }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.product.name)
                            .font(.body.weight(.medium))
                            .strikethrough(item.purchased)
                            .foregroundStyle(item.purchased ? .secondary : .primary)
                        HStack(spacing: 6) {
                            Text(ShoppingPricing.formatQuantity(item.quantity, unit: item.unit))
                            if let subtitle = item.product.subtitle {
                                Text("· \(subtitle)")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        if let total = item.totalPrice {
                            Text(total.money(currency))
                                .font(.body.weight(.semibold))
                                .monospacedDigit()
                            if let up = item.unitPrice {
                                Text("\(up.money(currency))/\(item.unit.shortLabel)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        } else {
                            Text("Set price")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.brand)
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) {
                Task { await deleteItem(item) }
            }
        }
    }

    private func reload() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            detail = try await model.fetchList(id: listId)
        } catch is CancellationError {
            return
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func togglePurchased(_ item: ShoppingListItem) async {
        do {
            _ = try await model.updateItem(
                listId: listId,
                itemId: item.id,
                UpdateShoppingItemInput(
                    unit: item.unit,
                    quantity: item.quantity,
                    unitPrice: item.unitPrice,
                    totalPrice: item.totalPrice,
                    purchased: !item.purchased,
                    notes: item.notes
                )
            )
            await reload()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func deleteItem(_ item: ShoppingListItem) async {
        do {
            try await model.deleteItem(listId: listId, itemId: item.id)
            await reload()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func complete() async {
        isActing = true
        errorMessage = nil
        defer { isActing = false }
        do {
            detail = try await model.completeList(id: listId)
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func reopen() async {
        isActing = true
        errorMessage = nil
        defer { isActing = false }
        do {
            detail = try await model.reopenList(id: listId)
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func duplicate() async {
        isActing = true
        errorMessage = nil
        defer { isActing = false }
        do {
            let created = try await model.duplicateList(id: listId)
            duplicatedListId = created.id
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func deleteList(deleteExpense: Bool) async {
        isActing = true
        errorMessage = nil
        defer { isActing = false }
        do {
            try await model.deleteList(id: listId, deleteExpense: deleteExpense)
            dismiss()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}
