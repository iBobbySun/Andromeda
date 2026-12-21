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

    /// Incremented whenever a place is selected so owners can react
    /// (for example, recalculate the route).
    @Published private(set) var selectionVersion: Int = 0

    init(name: String = "", coordinate: CLLocationCoordinate2D? = nil) {
        self.name = name
        self.coordinate = coordinate
        self.manualLat = coordinate.map { String(format: "%.6f", $0.latitude) } ?? ""
        self.manualLon = coordinate.map { String(format: "%.6f", $0.longitude) } ?? ""
    }

    /// Searches by free text. Pasted "lat, lon" coordinates are converted
    /// directly using `manualCRS` without issuing a network search.
    func search() {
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

        isSearching = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = rawQuery
        MKLocalSearch(request: request).start { [weak self] response, _ in
            DispatchQueue.main.async {
                guard let self = self else { return }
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
        let latText = manualLat.trimmingCharacters(in: .whitespaces)
        let lonText = manualLon.trimmingCharacters(in: .whitespaces)
        guard let lat = Double(latText),
              let lon = Double(lonText),
              (-90...90).contains(lat),
              (-180...180).contains(lon) else {
            UIApplication.shared.alert(body: String(localized: "Enter a valid latitude and longitude."))
            return
        }
        let wgs = CoordTransform.toWgs84(
            CLLocationCoordinate2D(latitude: lat, longitude: lon),
            from: manualCRS
        )
        let label = String(format: "%.4f, %.4f", wgs.latitude, wgs.longitude)
        select(coordinate: wgs, name: label)
    }

    /// Selects a MapKit search result, converting its map coordinate to WGS-84.
    func select(mapItem item: MKMapItem, defaultName: String) {
        let wgs = CoordTransform.mapToWgs84(item.placemark.coordinate, mode: .current)
        select(coordinate: wgs, name: item.name ?? defaultName)
    }

    /// Selects a WGS-84 place from favorites or any other source.
    func select(coordinate: CLLocationCoordinate2D, name: String) {
        self.coordinate = coordinate
        self.name = name
        manualLat = String(format: "%.6f", coordinate.latitude)
        manualLon = String(format: "%.6f", coordinate.longitude)
        results = []
        query = ""
        selectionVersion += 1
    }

    /// Swaps selections with another endpoint model. Does not bump
    /// `selectionVersion`; the caller triggers route recalculation once.
    func swap(with other: PlaceInputModel) {
        let oldName = name
        let oldCoordinate = coordinate
        let oldLat = manualLat
        let oldLon = manualLon

        name = other.name
        coordinate = other.coordinate
        manualLat = other.manualLat
        manualLon = other.manualLon

        other.name = oldName
        other.coordinate = oldCoordinate
        other.manualLat = oldLat
        other.manualLon = oldLon

        results = []
        other.results = []
    }
}
