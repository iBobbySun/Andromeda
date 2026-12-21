//
//  SavedRoute.swift
//  Andromeda
//
//  Persists navigation and GPX routes in WGS-84 for offline replay.
//

import CoreLocation
import Foundation
import AndromedaCore

struct CodableCoordinate: Codable, Equatable {
    var latitude: Double
    var longitude: Double

    var clCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    init(_ coordinate: CLLocationCoordinate2D) {
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
    }
}

enum RouteSourceType: String, Codable {
    case appleMaps
    case gpx

    var localizedBadge: String {
        switch self {
        case .appleMaps: return String(localized: "Navigation")
        case .gpx: return "GPX"
        }
    }
}

struct SavedRoute: Codable, Identifiable {
    var id: UUID = UUID()
    var name: String
    var startName: String
    var endName: String
    var sourceType: RouteSourceType
    var travelMode: String
    var speedMultiplier: Double
    var distance: Double
    /// Stored strictly in WGS-84.
    var coordinates: [CodableCoordinate]
    var createdAt: Date = Date()

    var clCoordinates: [CLLocationCoordinate2D] {
        coordinates.map { $0.clCoordinate }
    }

    var resolvedTravelMode: TravelMode {
        TravelMode(rawValue: travelMode) ?? .driving
    }

    var distanceText: String {
        if distance >= 1000 {
            return String(format: "%.1f km", distance / 1000.0)
        }
        return String(format: "%.0f m", distance)
    }
}

class SavedRouteManager: ObservableObject {
    static let shared = SavedRouteManager()

    @Published var routes: [SavedRoute] = []

    private let store = JSONFileStore<[SavedRoute]>(
        url: AppGroupPaths.fileURL(named: "saved_routes.json")
    )

    init() {
        load()
    }

    func load() {
        do {
            if let decoded = try store.load() {
                routes = decoded
            }
        } catch {
            StorageLog.logger.error("Failed to load saved routes: \(error.localizedDescription, privacy: .public)")
        }
    }

    func save() {
        do {
            try store.save(routes)
        } catch {
            StorageLog.logger.error("Failed to save saved routes: \(error.localizedDescription, privacy: .public)")
        }
    }

    func add(_ route: SavedRoute) {
        var prepared = route
        if prepared.coordinates.count > 5000 {
            let simplified = DouglasPeucker.simplify(
                prepared.clCoordinates,
                toleranceMeters: 1.5
            )
            prepared.coordinates = simplified.map { CodableCoordinate($0) }
        }
        routes.insert(prepared, at: 0)
        save()
    }

    func rename(id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = routes.firstIndex(where: { $0.id == id }) else {
            return
        }
        routes[idx].name = trimmed
        save()
    }

    func update(_ route: SavedRoute) {
        guard let idx = routes.firstIndex(where: { $0.id == route.id }) else {
            return
        }
        var prepared = route
        if prepared.coordinates.count > 5000 {
            let simplified = DouglasPeucker.simplify(
                prepared.clCoordinates,
                toleranceMeters: 1.5
            )
            prepared.coordinates = simplified.map { CodableCoordinate($0) }
        }
        routes[idx] = prepared
        save()
    }

    func delete(at offsets: IndexSet) {
        routes.remove(atOffsets: offsets)
        save()
    }

    func delete(id: UUID) {
        routes.removeAll { $0.id == id }
        save()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        routes.move(fromOffsets: source, toOffset: destination)
        save()
    }
}
