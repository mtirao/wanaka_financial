import Charts
import MapKit
import PersonalFinancialKit
import SwiftUI

struct ProductPriceCompareView: View {
    let model: ShoppingModel
    let product: Product

    @State private var comparison: ProductPriceComparison?
    @State private var errorMessage: String?
    @State private var isLoading = false

    var body: some View {
        List {
            if let errorMessage {
                Section { ErrorBanner(message: errorMessage) }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }

            if let comparison {
                if let cheapest = comparison.stores.first {
                    Section("Cheapest Store") {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Label(cheapest.store.name, systemImage: "rosette")
                                    .font(.headline)
                                    .foregroundStyle(Color.brand)
                                Spacer()
                                Text("\(cheapest.latestNormalizedPrice.money(comparison.currency)) / \(comparison.normalizedUnit)")
                                    .font(.headline)
                                    .monospacedDigit()
                            }
                            if let address = cheapest.store.address {
                                Text(address)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if let lat = cheapest.store.latitude, let lon = cheapest.store.longitude {
                                Button {
                                    openInMaps(name: cheapest.store.name, latitude: lat, longitude: lon)
                                } label: {
                                    Label("Open in Apple Maps", systemImage: "map")
                                        .font(.caption.weight(.semibold))
                                }
                                .padding(.top, 2)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    let allPoints: [(date: Date, store: String, price: Double)] = comparison.stores.flatMap { s in
                        s.observations.compactMap { o in
                            guard let d = CalendarDay.date(from: o.date) else { return nil }
                            return (d, s.store.name, NSDecimalNumber(decimal: o.normalizedUnitPrice).doubleValue)
                        }
                    }

                    if allPoints.count >= 2 {
                        Section("Price history (\(comparison.currency) / \(comparison.normalizedUnit))") {
                            Chart(Array(allPoints.enumerated()), id: \.offset) { _, pt in
                                LineMark(
                                    x: .value("Date", pt.date),
                                    y: .value("Price", pt.price)
                                )
                                .foregroundStyle(by: .value("Store", pt.store))
                                PointMark(
                                    x: .value("Date", pt.date),
                                    y: .value("Price", pt.price)
                                )
                                .foregroundStyle(by: .value("Store", pt.store))
                            }
                            .frame(height: 180)
                            .padding(.vertical, 6)
                        }
                    }

                    Section("By store (cheapest first)") {
                        ForEach(comparison.stores) { row in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(row.store.name).font(.body.weight(.medium))
                                    Spacer()
                                    Text("\(row.latestNormalizedPrice.money(comparison.currency)) / \(comparison.normalizedUnit)")
                                        .font(.body.weight(.semibold))
                                        .monospacedDigit()
                                }
                                HStack(spacing: 10) {
                                    Text("Best \(row.minNormalizedPrice.money(comparison.currency))")
                                    Text("Avg \(row.avgNormalizedPrice.money(comparison.currency))")
                                    Spacer()
                                    Text(row.lastPurchasedAt.mediumDate)
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } else {
                    Section {
                        ContentUnavailableView {
                            Label("No price history yet", systemImage: "chart.line.uptrend.xyaxis")
                        } description: {
                            Text("Complete a shopping list containing \(product.name) with a price to compare stores.")
                        }
                        .listRowBackground(Color.clear)
                    }
                }
            } else if isLoading {
                Section { ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear) }
            }
        }
        .insetGroupedList()
        .navigationTitle(product.name)
        .inlineNavigationTitle()
        .task(id: product.id) { await load() }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            comparison = try await model.productPrices(id: product.id)
        } catch is CancellationError {
            return
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func openInMaps(name: String, latitude: Double, longitude: Double) {
        let placemark = MKPlacemark(coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
        let item = MKMapItem(placemark: placemark)
        item.name = name
        item.openInMaps()
    }
}
