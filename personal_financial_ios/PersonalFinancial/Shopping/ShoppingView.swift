import PersonalFinancialKit
import SwiftUI

struct ShoppingView: View {
    @Environment(SessionStore.self) private var session
    @Environment(NavigationCoordinator.self) private var coordinator
    @State var model: ShoppingModel

    @State private var tab: ShoppingTab = .lists
    @State private var searchText = ""
    @State private var showingNewList = false
    @State private var storeEditor: StoreTarget?
    @State private var productEditor: ProductTarget?
    @State private var createdListId: String?

    enum ShoppingTab: String, CaseIterable, Identifiable {
        case lists = "Lists"
        case stores = "Stores"
        case prices = "Prices"
        var id: String { rawValue }
    }

    enum StoreTarget: Identifiable {
        case add
        case edit(Store)
        var id: String { if case .edit(let s) = self { s.id } else { "add" } }
    }

    enum ProductTarget: Identifiable {
        case add
        case edit(Product)
        var id: String { if case .edit(let p) = self { p.id } else { "add" } }
    }

    var body: some View {
        List {
            Section {
                VStack(spacing: 10) {
                    Picker("Section", selection: $tab) {
                        ForEach(ShoppingTab.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    InvestorProfileBanner()
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }.padding(.vertical, 8)

            if let error = model.loadError {
                Section {
                    ErrorBanner(message: error)
                    Button("Try again") { Task { await model.loadAll() } }
                }
            }

            switch tab {
            case .lists:
                listsContent
            case .stores:
                storesContent
            case .prices:
                pricesContent
            }
        }
        .insetGroupedList()
        .navigationTitle("Shopping")
        .toolbar {
            ToolbarItemGroup(placement: .trailingAction) {
                Button {
                    coordinator.requireInvestorProfile(session: session) {
                        switch tab {
                        case .lists: showingNewList = true
                        case .stores: storeEditor = .add
                        case .prices: productEditor = .add
                        }
                    }
                } label: {
                    Label("Add", systemImage: "plus")
                }
                AccountMenu()
            }
        }
        .refreshable { await model.loadAll() }
        .task { await model.loadAll() }
        .sheet(isPresented: $showingNewList) {
            ShoppingListEditorSheet(model: model) { created in
                createdListId = created.id
            }
        }
        .sheet(item: $storeEditor) { target in
            let store: Store? = { if case .edit(let s) = target { s } else { nil } }()
            StoreEditorSheet(model: model, editing: store)
        }
        .sheet(item: $productEditor) { target in
            let product: Product? = { if case .edit(let p) = target { p } else { nil } }()
            ProductEditorSheet(model: model, editing: product)
        }
        .navigationDestination(item: $createdListId) { listId in
            ShoppingListDetailView(model: model, listId: listId)
        }
    }

    @ViewBuilder
    private var listsContent: some View {
        let openLists = model.lists.filter { $0.status == .open }
        let completedLists = model.lists.filter { $0.status == .completed }

        if model.lists.isEmpty && !model.isLoading {
            Section {
                ContentUnavailableView {
                    Label("No shopping lists yet", systemImage: "cart")
                } description: {
                    Text("Create a list for your next store run. Completing it logs the expense and builds your price history.")
                } actions: {
                    Button("New shopping list") {
                        coordinator.requireInvestorProfile(session: session) {
                            showingNewList = true
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.brand)
                }
                .listRowBackground(Color.clear)
            }
            .frame(maxWidth: .infinity)
            .containerRelativeFrame(.vertical) { length, _ in
                max(length - 120, 280)
            }
            .listRowInsets(EdgeInsets())
        } else {
            if !openLists.isEmpty {
                Section("Active") {
                    ForEach(openLists) { list in
                        NavigationLink {
                            ShoppingListDetailView(model: model, listId: list.id)
                        } label: {
                            listRow(list)
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: false) {
                            Button("Duplicate", systemImage: "doc.on.doc") {
                                duplicateList(id: list.id)
                            }
                            .tint(.brand)
                        }
                        .contextMenu {
                            Button("Duplicate list", systemImage: "doc.on.doc") {
                                duplicateList(id: list.id)
                            }
                        }
                    }
                }
            }
            if !completedLists.isEmpty {
                Section("History") {
                    ForEach(completedLists) { list in
                        NavigationLink {
                            ShoppingListDetailView(model: model, listId: list.id)
                        } label: {
                            listRow(list)
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: false) {
                            Button("Duplicate", systemImage: "doc.on.doc") {
                                duplicateList(id: list.id)
                            }
                            .tint(.brand)
                        }
                        .contextMenu {
                            Button("Duplicate list", systemImage: "doc.on.doc") {
                                duplicateList(id: list.id)
                            }
                        }
                    }
                }
            }
        }
    }

    private func duplicateList(id: String) {
        coordinator.requireInvestorProfile(session: session) {
            Task {
                do {
                    let created = try await model.duplicateList(id: id)
                    createdListId = created.id
                } catch {
                    model.loadError = (error as? APIError)?.errorDescription ?? error.localizedDescription
                }
            }
        }
    }

    private func listRow(_ list: ShoppingListSummary) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(list.displayTitle).font(.body.weight(.medium)).lineLimit(1)
                HStack(spacing: 8) {
                    Text(list.shoppingDate.mediumDate)
                    Text("· \(list.purchasedCount)/\(list.itemCount) items")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(list.totalAmount.money(list.currency))
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                if list.expenseId != nil {
                    Text("Logged")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.brand)
                }
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var storesContent: some View {
        if model.stores.isEmpty && !model.isLoading {
            Section {
                ContentUnavailableView {
                    Label("No stores saved", systemImage: "storefront")
                } description: {
                    Text("Add stores with their address or pick them directly on Apple Maps.")
                } actions: {
                    Button("Add store") {
                        coordinator.requireInvestorProfile(session: session) {
                            storeEditor = .add
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.brand)
                }
                .listRowBackground(Color.clear)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .listRowInsets(EdgeInsets())
        } else {
            Section("Saved stores (\(model.stores.count))") {
                ForEach(model.stores) { store in
                    Button {
                        coordinator.requireInvestorProfile(session: session) {
                            storeEditor = .edit(store)
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(store.name).font(.body.weight(.medium))
                                if let address = store.address {
                                    Text(address)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                } else {
                                    Text("No address")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            Spacer()
                            if store.hasCoordinates {
                                Image(systemName: "mappin.circle.fill")
                                    .foregroundStyle(Color.brand)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .listRowInsets(EdgeInsets())
            }
        }
    }

    @ViewBuilder
    private var pricesContent: some View {
        Section {
            TextField("Filter products, brands…", text: $searchText)
        }

        let needle = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = model.products.filter { p in
            needle.isEmpty
                || p.name.lowercased().contains(needle)
                || (p.brand?.lowercased().contains(needle) ?? false)
                || (p.presentation?.lowercased().contains(needle) ?? false)
        }

        if filtered.isEmpty && !model.isLoading {
            Section {
                ContentUnavailableView {
                    Label("No products", systemImage: "tag")
                } description: {
                    Text("Products you add to shopping lists appear here so you can see where each one is cheapest.")
                } actions: {
                    Button("Add product") {
                        coordinator.requireInvestorProfile(session: session) {
                            productEditor = .add
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.brand)
                }
                .listRowBackground(Color.clear)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .listRowInsets(EdgeInsets())
            
        } else {
            Section("Products (\(filtered.count))") {
                ForEach(filtered) { product in
                    NavigationLink {
                        ProductPriceCompareView(model: model, product: product)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(product.name).font(.body.weight(.medium))
                                if let subtitle = product.subtitle {
                                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(product.defaultUnit.shortLabel)
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.secondarySystemBackground, in: Capsule())
                        }
                    }
                    .swipeActions(edge: .leading) {
                        Button("Edit", systemImage: "pencil") {
                            coordinator.requireInvestorProfile(session: session) {
                                productEditor = .edit(product)
                            }
                        }
                        .tint(.brand)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .listRowInsets(EdgeInsets())
        }
    }
}
