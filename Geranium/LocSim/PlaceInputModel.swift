//
//  PlaceInputModel.swift
//  Andromeda
//
//  Shared input state machine for picking a place by search, pasted or manual
//  coordinates (with CRS conversion) and favorites. Reused by the scheduled
//  task editor and, in later PRs, by the other location pickers.
//

import CoreLocation
import Foundation
import MapKit
import UIKit
import AndromedaCore

@MainActor
final class PlaceInputModel: ObservableObject {
    @Published var name: String
    @Published var coordinate: CLLocationCoordinate2D?
    @Published var query: String = ""
    @Published var results: [MKMapItem] = []
    @Published var isSearching: Bool = false
    @Published var showManual: Bool = false
    @Published var manualLat: String
    @Published var manualLon: String
    @Published var manualCRS: CoordinateSystem = .wgs84

    /// Raw Apple Maps coordinate and address of the last chosen search result.
    @Published var mapCoordinate: CLLocationCoordinate2D?
    @Published var selectedAddress: String = ""

    /// Incremented whenever a place is selected so owners can react
    /// (for example, recalculate the route).
    @Published private(set) var selectionVersion: Int = 0

    private var activeSearch: MKLocalSearch?
    private var searchGeneration: Int = 0

    init(
        name: String = "",
        coordinate: CLLocationCoordinate2D? = nil,
        manualLat: String? = nil,
        manualLon: String? = nil,
        manualCRS: CoordinateSystem = .wgs84
    ) {
        self.name = name
        self.coordinate = coordinate
        self.manualLat = manualLat ?? coordinate.map { String(format: "%.6f", $0.latitude) } ?? ""
        self.manualLon = manualLon ?? coordinate.map { String(format: "%.6f", $0.longitude) } ?? ""
        self.manualCRS = manualCRS
    }

    /// Manual coordinate fields parsed with comma decimal separators.
    var parsedManualCoordinate: CLLocationCoordinate2D? {
        let latText = manualLat
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let lonText = manualLon
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let latVal = Double(latText),
              let lonVal = Double(lonText),
              (-90...90).contains(latVal),
              (-180...180).contains(lonVal) else {
            return nil
        }
        return CLLocationCoordinate2D(latitude: latVal, longitude: lonVal)
    }

    /// Manual coordinate converted to WGS-84 using `manualCRS`.
    var convertedManualWGS84: CLLocationCoordinate2D? {
        guard let raw = parsedManualCoordinate else { return nil }
        return CoordTransform.toWgs84(raw, from: manualCRS)
    }

    /// Cancels any in-flight MapKit search and invalidates its callback.
    func cancelSearch() {
        activeSearch?.cancel()
        activeSearch = nil
        searchGeneration += 1
        isSearching = false
    }

    /// Searches by free text. Pasted "lat, lon" coordinates are converted
    /// directly using `manualCRS` without issuing a network search.
    func search() {
        cancelSearch()
        let rawQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawQuery.isEmpty else { return }

        if let parsed = CoordTransform.parseCoordinateString(rawQuery) {
            let wgs = CoordTransform.toWgs84(
                CLLocationCoordinate2D(latitude: parsed.lat, longitude: parsed.lon),
                from: manualCRS
            )
            let label = String(format: "%.4f, %.4f", wgs.latitude, wgs.longitude)
            select(coordinate: wgs, name: label)
            return
        }

        let generation = searchGeneration
        isSearching = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = rawQuery
        let localSearch = MKLocalSearch(request: request)
        activeSearch = localSearch
        localSearch.start { [weak self] response, _ in
            DispatchQueue.main.async {
                guard let self = self, self.searchGeneration == generation else { return }
                self.activeSearch = nil
                self.isSearching = false
                self.results = response?.mapItems ?? []
                if self.results.isEmpty {
                    UIApplication.shared.alert(body: String(
                        format: String(localized: "No results found for '%@'"),
                        rawQuery
                    ))
                }
            }
        }
    }

    /// Applies the manual latitude/longitude fields using `manualCRS`.
    func applyManualCoordinate() {
        guard let raw = parsedManualCoordinate else {
            UIApplication.shared.alert(body: String(localized: "Enter a valid latitude and longitude."))
            return
        }
        let wgs = CoordTransform.toWgs84(raw, from: manualCRS)
        let label = String(format: "%.4f, %.4f", wgs.latitude, wgs.longitude)
        select(coordinate: wgs, name: label)
    }

    /// Selects a MapKit search result, converting its map coordinate to WGS-84.
    func select(mapItem item: MKMapItem, defaultName: String) {
        let wgs = CoordTransform.mapToWgs84(item.placemark.coordinate, mode: .current)
        select(coordinate: wgs, name: item.name ?? defaultName)
        mapCoordinate = item.placemark.coordinate
        selectedAddress = item.placemark.title ?? ""
    }

    /// Selects a WGS-84 place from favorites or any other source.
    func select(coordinate: CLLocationCoordinate2D, name: String) {
        cancelSearch()
        self.coordinate = coordinate
        self.name = name
        manualLat = String(format: "%.6f", coordinate.latitude)
        manualLon = String(format: "%.6f", coordinate.longitude)
        manualCRS = .wgs84
        mapCoordinate = nil
        selectedAddress = ""
        results = []
        query = ""
        selectionVersion += 1
    }

    /// Swaps selections with another endpoint model. Does not bump
    /// `selectionVersion`; the caller triggers route recalculation once.
    func swap(with other: PlaceInputModel) {
        cancelSearch()
        other.cancelSearch()

        let oldName = name
        let oldCoordinate = coordinate
        let oldLat = manualLat
        let oldLon = manualLon
        let oldCRS = manualCRS
        let oldMapCoordinate = mapCoordinate
        let oldAddress = selectedAddress

        name = other.name
        coordinate = other.coordinate
        manualLat = other.manualLat
        manualLon = other.manualLon
        manualCRS = other.manualCRS
        mapCoordinate = other.mapCoordinate
        selectedAddress = other.selectedAddress

        other.name = oldName
        other.coordinate = oldCoordinate
        other.manualLat = oldLat
        other.manualLon = oldLon
        other.manualCRS = oldCRS
        other.mapCoordinate = oldMapCoordinate
        other.selectedAddress = oldAddress

        results = []
        other.results = []
    }
}
