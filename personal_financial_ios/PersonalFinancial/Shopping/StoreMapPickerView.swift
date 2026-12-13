import Contacts
import CoreLocation
import MapKit
import SwiftUI

struct PickedStoreLocation: Equatable, Sendable {
    let name: String?
    let address: String
    let latitude: Double
    let longitude: Double
}

struct StorePlaceResult: Identifiable, Hashable, Sendable {
    let id: UUID
    let title: String
    let address: String
    let latitude: Double
    let longitude: Double
    let isPointOfInterest: Bool
    let hasStreetAddress: Bool

    init(
        id: UUID = UUID(),
        title: String,
        address: String,
        latitude: Double,
        longitude: Double,
        isPointOfInterest: Bool,
        hasStreetAddress: Bool
    ) {
        self.id = id
        self.title = title
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.isPointOfInterest = isPointOfInterest
        self.hasStreetAddress = hasStreetAddress
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    func formattedDistance(from origin: CLLocationCoordinate2D?) -> String? {
        guard let origin else { return nil }
        let start = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
        let end = CLLocation(latitude: latitude, longitude: longitude)
        let meters = start.distance(from: end)
        return Measurement(value: meters, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road))
    }
}

/// Requests and exposes the device's current location for centering store searches.
@MainActor
@Observable
final class StoreLocationManager: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()

    var currentCoordinate: CLLocationCoordinate2D?
    var authorizationStatus: CLAuthorizationStatus
    var isLocating = false

    override init() {
        self.authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var isAuthorized: Bool {
        switch authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            true
        default:
            false
        }
    }

    func requestLocationIfNeeded() {
        let status = manager.authorizationStatus
        authorizationStatus = status
        switch status {
        case .notDetermined:
            isLocating = true
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            isLocating = true
            manager.requestLocation()
        default:
            isLocating = false
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if self.isAuthorized {
                self.isLocating = true
                self.manager.requestLocation()
            } else {
                self.isLocating = false
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coordinate = locations.last?.coordinate
        Task { @MainActor in
            self.isLocating = false
            if let coordinate {
                self.currentCoordinate = coordinate
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.isLocating = false
        }
    }
}

enum StorePlaceSearch {
    struct SearchResponse: Sendable {
        let results: [StorePlaceResult]
        let region: MKCoordinateRegion?
    }

    static func search(
        query: String,
        near userCoordinate: CLLocationCoordinate2D?,
        visibleRegion: MKCoordinateRegion? = nil,
        maxResults: Int = 20
    ) async throws -> SearchResponse {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SearchResponse(results: [], region: nil)
        }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = trimmed
        if let userCoordinate {
            request.region = MKCoordinateRegion(
                center: userCoordinate,
                latitudinalMeters: 12_000,
                longitudinalMeters: 12_000
            )
        } else if let visibleRegion {
            request.region = visibleRegion
        }

        let response = try await MKLocalSearch(request: request).start()
        var results = response.mapItems.prefix(maxResults).map { item in
            let coord = item.placemark.coordinate
            return StorePlaceResult(
                title: item.name ?? trimmed,
                address: formatPlacemark(item.placemark),
                latitude: coord.latitude,
                longitude: coord.longitude,
                isPointOfInterest: item.pointOfInterestCategory != nil,
                hasStreetAddress: !(item.placemark.thoroughfare ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            )
        }

        if let userCoordinate {
            let origin = CLLocation(latitude: userCoordinate.latitude, longitude: userCoordinate.longitude)
            results.sort { lhs, rhs in
                let d1 = CLLocation(latitude: lhs.latitude, longitude: lhs.longitude).distance(from: origin)
                let d2 = CLLocation(latitude: rhs.latitude, longitude: rhs.longitude).distance(from: origin)
                return d1 < d2
            }
        }

        let region = framingRegion(for: results, userCoordinate: userCoordinate) ?? response.boundingRegion
        return SearchResponse(results: results, region: region)
    }

    static func resolveAddress(for result: StorePlaceResult) async -> String {
        let existing = result.address.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.hasStreetAddress && !existing.isEmpty {
            return existing
        }
        let geocoded = await reverseGeocode(result.coordinate)
        return geocoded.isEmpty ? existing : geocoded
    }

    static func reverseGeocode(_ coordinate: CLLocationCoordinate2D) async -> String {
        let geocoder = CLGeocoder()
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let placemark = try? await geocoder.reverseGeocodeLocation(location).first else {
            return ""
        }
        return formatPlacemark(placemark)
    }

    static func formatPlacemark(_ p: CLPlacemark) -> String {
        if let postalAddress = p.postalAddress {
            let formatted = CNPostalAddressFormatter.string(from: postalAddress, style: .mailingAddress)
            let singleLine = formatted
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
            if !singleLine.isEmpty {
                return singleLine
            }
        }

        let street = [p.subThoroughfare, p.thoroughfare].compactMap { $0 }.joined(separator: " ")
        let cityLine = [p.locality, p.administrativeArea, p.postalCode].compactMap { $0 }.joined(separator: " ")
        return [street, cityLine, p.country]
            .map { $0?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    /// Computes a coordinate region framing nearby search results (and the user's location when close by).
    static func framingRegion(
        for results: [StorePlaceResult],
        userCoordinate: CLLocationCoordinate2D?
    ) -> MKCoordinateRegion? {
        guard !results.isEmpty else { return nil }
        if results.count == 1 {
            return MKCoordinateRegion(
                center: results[0].coordinate,
                span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
            )
        }

        var coords = results.map(\.coordinate)
        if let userCoordinate {
            let origin = CLLocation(latitude: userCoordinate.latitude, longitude: userCoordinate.longitude)
            let nearby = results.filter {
                CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: origin) <= 25_000
            }
            if nearby.count >= 2 {
                coords = nearby.map(\.coordinate) + [userCoordinate]
            } else if let first = results.first,
                      CLLocation(latitude: first.latitude, longitude: first.longitude).distance(from: origin) <= 25_000 {
                coords.append(userCoordinate)
            }
        }

        guard let minLat = coords.map(\.latitude).min(),
              let maxLat = coords.map(\.latitude).max(),
              let minLon = coords.map(\.longitude).min(),
              let maxLon = coords.map(\.longitude).max() else {
            return nil
        }

        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2,
            longitude: (minLon + maxLon) / 2
        )
        let span = MKCoordinateSpan(
            latitudeDelta: max((maxLat - minLat) * 1.35, 0.008),
            longitudeDelta: max((maxLon - minLon) * 1.35, 0.008)
        )
        return MKCoordinateRegion(center: center, span: span)
    }

    /// Returns the nearest search result within `maxPoints` of a tapped point on the map.
    @MainActor
    static func nearestResult(
        to screenPoint: CGPoint,
        in results: [StorePlaceResult],
        proxy: MapProxy,
        maxPoints: CGFloat = 28
    ) -> StorePlaceResult? {
        var best: (result: StorePlaceResult, distance: CGFloat)?
        for result in results {
            guard let pinPoint = proxy.convert(result.coordinate, to: .local) else { continue }
            let dx = pinPoint.x - screenPoint.x
            let dy = pinPoint.y - screenPoint.y
            let distance = hypot(dx, dy)
            if distance <= maxPoints, best == nil || distance < best!.distance {
                best = (result, distance)
            }
        }
        return best?.result
    }
}

struct StoreMapPinView: View {
    let title: String
    let isSelected: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(isSelected ? Color.brand : Color.orange)
                .frame(width: isSelected ? 36 : 30, height: isSelected ? 36 : 30)
                .shadow(color: .black.opacity(0.22), radius: 4, y: 2)

            Circle()
                .strokeBorder(.white, lineWidth: isSelected ? 2.5 : 2)
                .frame(width: isSelected ? 36 : 30, height: isSelected ? 36 : 30)

            Image(systemName: isSelected ? "checkmark" : "storefront.fill")
                .font(.system(size: isSelected ? 14 : 12, weight: .bold))
                .foregroundStyle(.white)
        }
        .scaleEffect(isSelected ? 1.08 : 1.0)
        .animation(.snappy(duration: 0.2), value: isSelected)
        .accessibilityLabel(title)
    }
}

/// Native Apple MapKit store picker (iOS 17+ & macOS 14+):
/// search by store name or address via `MKLocalSearch`, or tap anywhere on the map
/// to drop a pin and reverse-geocode the street address.
struct StoreMapPickerView: View {
    @Environment(\.dismiss) private var dismiss

    let initialName: String
    let initialAddress: String
    let initialLatitude: Double?
    let initialLongitude: Double?
    let onSelect: (PickedStoreLocation) -> Void

    @State private var locationManager = StoreLocationManager()
    @State private var searchQuery = ""
    @State private var searchResults: [StorePlaceResult] = []
    @State private var selectedResultID: UUID?
    @State private var isSearching = false
    @State private var hasSearched = false
    @State private var cameraPosition: MapCameraPosition
    @State private var visibleRegion: MKCoordinateRegion?
    @State private var pinCoordinate: CLLocationCoordinate2D?
    @State private var resolvedAddress: String = ""
    @State private var resolvedPlaceName: String?
    @State private var isGeocoding = false

    init(
        initialName: String = "",
        initialAddress: String = "",
        initialLatitude: Double? = nil,
        initialLongitude: Double? = nil,
        onSelect: @escaping (PickedStoreLocation) -> Void
    ) {
        self.initialName = initialName
        self.initialAddress = initialAddress
        self.initialLatitude = initialLatitude
        self.initialLongitude = initialLongitude
        self.onSelect = onSelect
        if let lat = initialLatitude, let lon = initialLongitude {
            let coord = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            _pinCoordinate = State(initialValue: coord)
            _resolvedAddress = State(initialValue: initialAddress)
            _cameraPosition = State(
                initialValue: .region(
                    MKCoordinateRegion(
                        center: coord,
                        span: MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015)
                    )
                )
            )
        } else {
            _cameraPosition = State(initialValue: .userLocation(fallback: .automatic))
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search store or address (e.g. Consum)", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .submitLabel(.search)
                        .onSubmit { Task { await runSearch() } }
                    if isSearching {
                        ProgressView().controlSize(.small)
                    } else if !searchQuery.isEmpty {
                        Button("Search") { Task { await runSearch() } }
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.secondarySystemBackground, in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal)
                .padding(.vertical, 8)

                if !searchResults.isEmpty {
                    List(searchResults) { result in
                        Button {
                            Task { await selectSearchResult(result) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: selectedResultID == result.id ? "checkmark.circle.fill" : "mappin.circle.fill")
                                    .foregroundStyle(selectedResultID == result.id ? Color.brand : Color.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(result.title)
                                            .font(.body.weight(.medium))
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
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.plain)
                    .frame(maxHeight: 200)
                } else if hasSearched && !isSearching {
                    Text("No nearby places found. Try another name or address, or tap on the map.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal)
                        .padding(.bottom, 6)
                }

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

                        if let pinCoordinate, selectedResultID == nil {
                            Marker(resolvedPlaceName ?? (initialName.isEmpty ? "Store" : initialName), coordinate: pinCoordinate)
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
                        if let tappedResult = StorePlaceSearch.nearestResult(
                            to: screenPoint,
                            in: searchResults,
                            proxy: proxy
                        ) {
                            Task { await selectSearchResult(tappedResult) }
                            return
                        }
                        if let coord = proxy.convert(screenPoint, from: .local) {
                            selectedResultID = nil
                            pinCoordinate = coord
                            resolvedPlaceName = nil
                            Task { await reverseGeocode(coord) }
                        }
                    }
                }
                .frame(minHeight: 300, maxHeight: .infinity)

                VStack(alignment: .leading, spacing: 8) {
                    if let pinCoordinate {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "mappin.circle.fill")
                                .foregroundStyle(Color.brand)
                            VStack(alignment: .leading, spacing: 2) {
                                if isGeocoding {
                                    Text("Detecting address…").font(.subheadline).foregroundStyle(.secondary)
                                } else {
                                    Text(resolvedAddress.isEmpty ? "Pinned location" : resolvedAddress)
                                        .font(.subheadline.weight(.medium))
                                }
                                Text(String(format: "%.5f, %.5f", pinCoordinate.latitude, pinCoordinate.longitude))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    } else {
                        Text("Search for a store or address above, tap a pin, or tap anywhere on the map.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        guard let pinCoordinate else { return }
                        onSelect(
                            PickedStoreLocation(
                                name: resolvedPlaceName,
                                address: resolvedAddress,
                                latitude: pinCoordinate.latitude,
                                longitude: pinCoordinate.longitude
                            )
                        )
                        dismiss()
                    } label: {
                        Text("Use This Location")
                    }
                    .buttonStyle(BrandButtonStyle())
                    .disabled(pinCoordinate == nil || isGeocoding)
                }
                .padding()
                .background(.bar)
            }
            .navigationTitle("Pick Store on Map")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                locationManager.requestLocationIfNeeded()
                if searchQuery.isEmpty {
                    let seed = !initialName.isEmpty ? initialName : initialAddress
                    if !seed.isEmpty {
                        searchQuery = seed
                    }
                }
                if let pinCoordinate, resolvedAddress.isEmpty {
                    Task { await reverseGeocode(pinCoordinate) }
                } else if pinCoordinate == nil && !searchQuery.isEmpty {
                    Task { await runSearch() }
                }
            }
            .onChange(of: locationManager.currentCoordinate?.latitude) { _, _ in
                guard let coord = locationManager.currentCoordinate else { return }
                if pinCoordinate == nil && searchResults.isEmpty {
                    withAnimation {
                        cameraPosition = .region(
                            MKCoordinateRegion(
                                center: coord,
                                latitudinalMeters: 5_000,
                                longitudinalMeters: 5_000
                            )
                        )
                    }
                    if !searchQuery.isEmpty {
                        Task { await runSearch() }
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 540, minHeight: 540)
        #endif
    }

    private func runSearch() async {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearching = true
        hasSearched = true
        defer { isSearching = false }

        do {
            let response = try await StorePlaceSearch.search(
                query: trimmed,
                near: locationManager.currentCoordinate,
                visibleRegion: visibleRegion
            )
            searchResults = response.results
            selectedResultID = nil
            if let region = response.region {
                withAnimation {
                    cameraPosition = .region(region)
                }
            }
        } catch {
            searchResults = []
        }
    }

    private func selectSearchResult(_ result: StorePlaceResult) async {
        let coord = result.coordinate
        selectedResultID = result.id
        pinCoordinate = coord
        resolvedPlaceName = result.isPointOfInterest ? result.title : nil
        withAnimation {
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: coord,
                    span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
                )
            )
        }
        isGeocoding = true
        resolvedAddress = await StorePlaceSearch.resolveAddress(for: result)
        isGeocoding = false
    }

    private func reverseGeocode(_ coordinate: CLLocationCoordinate2D) async {
        isGeocoding = true
        defer { isGeocoding = false }
        resolvedAddress = await StorePlaceSearch.reverseGeocode(coordinate)
    }
}

