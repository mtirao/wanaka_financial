import CoreLocation
import MapKit
import PersonalFinancialKit
import SwiftUI

struct StoreEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let model: ShoppingModel
    var editing: Store?
    var onSaved: ((Store) -> Void)?

    @State private var name: String
    @State private var address: String
    @State private var latitude: Double?
    @State private var longitude: Double?
    @State private var locationManager = StoreLocationManager()
    @State private var cameraPosition: MapCameraPosition
    @State private var visibleRegion: MKCoordinateRegion?
    @State private var searchResults: [StorePlaceResult] = []
    @State private var selectedResultID: UUID?
    @State private var activeSearchSource: SearchSource?
    @State private var isSearching = false
    @State private var hasSearched = false
    @State private var isResolvingAddress = false
    @State private var searchTask: Task<Void, Never>?
    @State private var suppressNextNameSearch = false
    @State private var suppressNextAddressSearch = false
    @State private var showingMapPicker = false
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var nameError: String?
    @State private var confirmingDelete = false
    @State private var saved = 0
    @FocusState private var focusedField: FocusField?

    private enum FocusField: Hashable {
        case name, address
    }

    private enum SearchSource {
        case name, address
    }

    init(model: ShoppingModel, editing: Store? = nil, onSaved: ((Store) -> Void)? = nil) {
        self.model = model
        self.editing = editing
        self.onSaved = onSaved
        _name = State(initialValue: editing?.name ?? "")
        _address = State(initialValue: editing?.address ?? "")
        _latitude = State(initialValue: editing?.latitude)
        _longitude = State(initialValue: editing?.longitude)
        if let lat = editing?.latitude, let lon = editing?.longitude {
            let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            _cameraPosition = State(
                initialValue: .region(
                    MKCoordinateRegion(
                        center: coord,
                        span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                    )
                )
            )
        } else {
            _cameraPosition = State(initialValue: .userLocation(fallback: .automatic))
        }
    }

    private var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? (editing?.name ?? "Store") : trimmed
    }

    private var identitySubtitle: String {
        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAddress.isEmpty {
            return trimmedAddress
        }
        if latitude != nil && longitude != nil {
            return "Pinned on Apple Maps"
        }
        return "No address saved"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    headerCard
                    if let errorMessage {
                        ErrorBanner(message: errorMessage)
                    }

                    ShoppingSheetField("Store name", error: nameError) {
                        HStack(spacing: 8) {
                            TextField("", text: $name, prompt: Text("e.g. Consum, Walmart, Trader Joe's"))
                                .textFieldStyle(.plain)
                                .focused($focusedField, equals: .name)
                                .submitLabel(.search)
                                .onSubmit {
                                    focusedField = nil
                                    triggerSearch(source: .name, immediate: true)
                                }

                            if isSearching && activeSearchSource == .name {
                                ProgressView()
                                    .controlSize(.small)
                            } else if !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Button {
                                    focusedField = nil
                                    triggerSearch(source: .name, immediate: true)
                                } label: {
                                    Image(systemName: "magnifyingglass")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Color.brand)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Search nearby stores by name")
                            }
                        }
                    }
                    .onChange(of: name) { _, _ in
                        nameError = nil
                        if suppressNextNameSearch {
                            suppressNextNameSearch = false
                            return
                        }
                        triggerSearch(source: .name, immediate: false)
                    }

                    ShoppingSheetField(
                        "Address",
                        trailing: isResolvingAddress ? "Detecting…" : "Optional",
                        error: nil
                    ) {
                        HStack(alignment: .top, spacing: 8) {
                            TextField("", text: $address, prompt: Text("Street, city, or search an address"), axis: .vertical)
                                .textFieldStyle(.plain)
                                .lineLimit(2...4)
                                .focused($focusedField, equals: .address)
                                .submitLabel(.search)
                                .onSubmit {
                                    focusedField = nil
                                    triggerSearch(source: .address, immediate: true)
                                }

                            if isResolvingAddress || (isSearching && activeSearchSource == .address) {
                                ProgressView()
                                    .controlSize(.small)
                                    .padding(.top, 2)
                            } else if !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Button {
                                    focusedField = nil
                                    triggerSearch(source: .address, immediate: true)
                                } label: {
                                    Image(systemName: "magnifyingglass")
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Color.brand)
                                }
                                .buttonStyle(.plain)
                                .padding(.top, 2)
                                .accessibilityLabel("Search address on map")
                            }
                        }
                    }
                    .onChange(of: address) { _, _ in
                        if suppressNextAddressSearch {
                            suppressNextAddressSearch = false
                            return
                        }
                        triggerSearch(source: .address, immediate: false)
                    }

                    mapLocationCard

                    if editing != nil {
                        deleteButton
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(editing == nil ? "Add Store" : "Edit Store")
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
                    title: editing == nil ? "Add store" : "Save changes",
                    savingTitle: "Saving…",
                    isSaving: isSaving
                ) {
                    Task { await save() }
                }
            }
            .sheet(isPresented: $showingMapPicker) {
                StoreMapPickerView(
                    initialName: name,
                    initialAddress: address,
                    initialLatitude: latitude,
                    initialLongitude: longitude
                ) { picked in
                    if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let pickedName = picked.name {
                        suppressNextNameSearch = true
                        name = pickedName
                        nameError = nil
                    }
                    if !picked.address.isEmpty {
                        suppressNextAddressSearch = true
                        address = picked.address
                    }
                    selectedResultID = nil
                    latitude = picked.latitude
                    longitude = picked.longitude
                    withAnimation(.snappy(duration: 0.25)) {
                        cameraPosition = .region(
                            MKCoordinateRegion(
                                center: CLLocationCoordinate2D(latitude: picked.latitude, longitude: picked.longitude),
                                span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                            )
                        )
                    }
                }
            }
            .confirmationDialog("Delete this store?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { Task { await remove() } }
            } message: {
                Text("Stores referenced by existing shopping lists cannot be deleted.")
            }
            .sensoryFeedback(.success, trigger: saved)
            .interactiveDismissDisabled(isSaving)
            .onAppear {
                locationManager.requestLocationIfNeeded()
                if editing == nil && name.isEmpty {
                    focusedField = .name
                }
            }
            .onDisappear {
                searchTask?.cancel()
            }
            .onChange(of: locationManager.currentCoordinate?.latitude) { _, _ in
                guard let coord = locationManager.currentCoordinate else { return }
                if latitude == nil && longitude == nil && searchResults.isEmpty {
                    withAnimation {
                        cameraPosition = .region(
                            MKCoordinateRegion(
                                center: coord,
                                latitudinalMeters: 5_000,
                                longitudinalMeters: 5_000
                            )
                        )
                    }
                }
                if activeSearchSource == .name,
                   latitude == nil,
                   name.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 {
                    triggerSearch(source: .name, immediate: true)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 460, idealWidth: 500, minHeight: 540, idealHeight: 640)
        #endif
    }

    // MARK: - Sections

    @ViewBuilder
    private var headerCard: some View {
        if editing != nil {
            ShoppingSheetIdentityCard(
                symbol: "storefront.fill",
                title: displayName,
                subtitle: identitySubtitle
            )
        } else {
            ShoppingSheetIntroHeader(
                symbol: "storefront.fill",
                description: "Search a store name or address to find nearby locations on Apple Maps and detect its address."
            )
        }
    }

    private var mapLocationCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("Map location")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    focusedField = nil
                    showingMapPicker = true
                } label: {
                    Label("Expand", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.brand)
                }
                .buttonStyle(.plain)

                if latitude != nil && longitude != nil {
                    Button(role: .destructive) {
                        withAnimation(.snappy(duration: 0.2)) {
                            self.latitude = nil
                            self.longitude = nil
                            self.selectedResultID = nil
                        }
                    } label: {
                        Text("Clear")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                MapReader { proxy in
                    Map(position: $cameraPosition) {
                        UserAnnotation()

                        ForEach(searchResults) { result in
                            Annotation(result.title, coordinate: result.coordinate) {
                                Button {
                                    Task { await selectSearchResult(result) }
                                } label: {
                                    StoreMapPinView(
                                        title: result.title,
                                        isSelected: selectedResultID == result.id
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if let latitude, let longitude, selectedResultID == nil {
                            Marker(displayName, coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
                                .tint(Color.brand)
                        }
                    }
                    .mapControls {
                        MapUserLocationButton()
                        MapCompass()
                        MapScaleView()
                    }
                    .onMapCameraChange(frequency: .onEnd) { context in
                        visibleRegion = context.region
                    }
                    .onTapGesture { screenPoint in
                        focusedField = nil
                        if let tappedResult = StorePlaceSearch.nearestResult(
                            to: screenPoint,
                            in: searchResults,
                            proxy: proxy
                        ) {
                            Task { await selectSearchResult(tappedResult) }
                            return
                        }
                        if let coord = proxy.convert(screenPoint, from: .local) {
                            Task { await dropCustomPin(at: coord) }
                        }
                    }
                }
                .frame(height: 240)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(10)

                if !searchResults.isEmpty {
                    Divider()

                    HStack {
                        Text(
                            "\(searchResults.count) \(searchResults.count == 1 ? "result" : "results") found — tap to select"
                        )
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        Spacer()
                        if isSearching {
                            ProgressView().controlSize(.mini)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 10)
                    .padding(.bottom, 6)

                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(searchResults.enumerated()), id: \.element.id) { index, result in
                                if index > 0 {
                                    Divider().padding(.leading, 44)
                                }
                                Button {
                                    Task { await selectSearchResult(result) }
                                } label: {
                                    HStack(alignment: .top, spacing: 10) {
                                        Image(systemName: selectedResultID == result.id ? "checkmark.circle.fill" : "mappin.circle.fill")
                                            .font(.body)
                                            .foregroundStyle(selectedResultID == result.id ? Color.brand : Color.orange)
                                            .padding(.top, 2)

                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(result.title)
                                                    .font(.subheadline.weight(.medium))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                if let distance = result.formattedDistance(from: locationManager.currentCoordinate) {
                                                    Text("· \(distance)")
                                                        .font(.caption)
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                            if !result.address.isEmpty {
                                                Text(result.address)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                            }
                                        }

                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(
                                        selectedResultID == result.id
                                            ? Color.brand.opacity(0.08)
                                            : Color.clear
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxHeight: 170)
                } else if hasSearched && !isSearching {
                    Divider()
                    Text("No nearby places found. Try another name or address, or tap on the map to place a pin.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                }

                Divider()

                HStack(spacing: 8) {
                    if isResolvingAddress {
                        ProgressView().controlSize(.mini)
                        Text("Detecting address…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if let latitude, let longitude {
                        Label(
                            String(format: "%.5f, %.5f", latitude, longitude),
                            systemImage: "mappin.and.ellipse"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    } else {
                        Label(
                            "Enter a store name or address, or tap on the map",
                            systemImage: "hand.tap"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
            .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            }
        }
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            confirmingDelete = true
        } label: {
            Label("Delete store", systemImage: "trash")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .tint(.red)
        .disabled(isSaving)
        .padding(.top, 4)
    }

    // MARK: - Search & Selection

    private func triggerSearch(source: SearchSource, immediate: Bool) {
        searchTask?.cancel()
        let rawQuery = source == .name ? name : address
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        let minLength = immediate ? 1 : (source == .name ? 2 : 4)
        guard trimmed.count >= minLength else {
            if trimmed.isEmpty && activeSearchSource == source {
                searchResults = []
                selectedResultID = nil
                hasSearched = false
            }
            return
        }

        activeSearchSource = source
        searchTask = Task {
            if !immediate {
                try? await Task.sleep(for: .milliseconds(source == .name ? 450 : 550))
            }
            guard !Task.isCancelled else { return }
            await performSearch(query: trimmed)
        }
    }

    private func performSearch(query: String) async {
        isSearching = true
        defer { isSearching = false }

        do {
            let response = try await StorePlaceSearch.search(
                query: query,
                near: locationManager.currentCoordinate,
                visibleRegion: visibleRegion
            )
            guard !Task.isCancelled else { return }
            hasSearched = true
            searchResults = response.results
            selectedResultID = nil
            if let region = response.region {
                withAnimation(.snappy(duration: 0.25)) {
                    cameraPosition = .region(region)
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            hasSearched = true
            searchResults = []
        }
    }

    private func selectSearchResult(_ result: StorePlaceResult) async {
        focusedField = nil
        selectedResultID = result.id
        latitude = result.latitude
        longitude = result.longitude

        withAnimation(.snappy(duration: 0.25)) {
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: result.coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                )
            )
        }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if (trimmedName.isEmpty && result.isPointOfInterest)
            || trimmedName.localizedCaseInsensitiveCompare(result.title) == .orderedSame {
            suppressNextNameSearch = true
            name = result.title
            nameError = nil
        }

        isResolvingAddress = true
        let resolved = await StorePlaceSearch.resolveAddress(for: result)
        guard selectedResultID == result.id else { return }
        isResolvingAddress = false
        if !resolved.isEmpty {
            suppressNextAddressSearch = true
            address = resolved
        }
    }

    private func dropCustomPin(at coordinate: CLLocationCoordinate2D) async {
        selectedResultID = nil
        latitude = coordinate.latitude
        longitude = coordinate.longitude
        isResolvingAddress = true
        let resolved = await StorePlaceSearch.reverseGeocode(coordinate)
        guard selectedResultID == nil,
              latitude == coordinate.latitude,
              longitude == coordinate.longitude else { return }
        isResolvingAddress = false
        if !resolved.isEmpty {
            suppressNextAddressSearch = true
            address = resolved
        }
    }

    // MARK: - Actions

    private func save() async {
        guard !isSaving else { return }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            nameError = "Enter a store name."
            focusedField = .name
            return
        }

        nameError = nil
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let trimmedAddr = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let input = StoreInput(
            name: trimmedName,
            address: trimmedAddr.isEmpty ? nil : trimmedAddr,
            latitude: latitude,
            longitude: longitude
        )
        do {
            let savedStore: Store
            if let editing {
                savedStore = try await model.updateStore(id: editing.id, input)
            } else {
                savedStore = try await model.createStore(input)
            }
            saved += 1
            onSaved?(savedStore)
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
            try await model.deleteStore(id: editing.id)
            dismiss()
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}


