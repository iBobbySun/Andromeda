//
//  SavedRoute.swift
//  Andromeda
//
//  Persists navigation and GPX routes in WGS-84 for offline replay.
//

import CoreLocation
import Foundation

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

    private let fileName = "saved_routes.json"

    init() {
        load()
    }

    private var storageURL: URL {
        if let groupURL = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: sharedUserDefaultsSuiteName
        ) {
            return groupURL.appendingPathComponent(fileName)
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent(fileName)
    }

    func load() {
        let url = storageURL
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([SavedRoute].self, from: data) else {
            return
        }
        routes = decoded
    }

    func save() {
        let url = storageURL
        guard let data = try? JSONEncoder().encode(routes) else { return }
        try? data.write(to: url, options: .atomic)
    }

    func add(_ route: SavedRoute) {
        var prepared = route
        if prepared.coordinates.count > 5000 {
            let simplified = Self.simplifyDouglasPeucker(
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
            let simplified = Self.simplifyDouglasPeucker(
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

    // MARK: - Douglas-Peucker Simplification (for huge GPX files)

    private static func simplifyDouglasPeucker(
        _ points: [CLLocationCoordinate2D],
        toleranceMeters: Double
    ) -> [CLLocationCoordinate2D] {
        guard points.count > 2 else { return points }

        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true

        var stack: [(Int, Int)] = [(0, points.count - 1)]
        while let (start, end) = stack.popLast() {
            guard end - start > 1 else { continue }
            var maxDist = 0.0
            var index = start

            for i in (start + 1)..<end {
                let d = perpendicularDistanceMeters(points[i], lineStart: points[start], lineEnd: points[end])
                if d > maxDist {
                    maxDist = d
                    index = i
                }
            }

            if maxDist > toleranceMeters {
                keep[index] = true
                stack.append((start, index))
                stack.append((index, end))
            }
        }

        return points.enumerated().compactMap { keep[$0.offset] ? $0.element : nil }
    }

    private static func perpendicularDistanceMeters(
        _ p: CLLocationCoordinate2D,
        lineStart a: CLLocationCoordinate2D,
        lineEnd b: CLLocationCoordinate2D
    ) -> Double {
        let midLatRad = a.latitude * .pi / 180.0
        let metersPerLat = 111_320.0
        let metersPerLon = 111_320.0 * max(cos(midLatRad), 0.01)

        let px = (p.longitude - a.longitude) * metersPerLon
        let py = (p.latitude - a.latitude) * metersPerLat
        let bx = (b.longitude - a.longitude) * metersPerLon
        let by = (b.latitude - a.latitude) * metersPerLat

        let lenSq = bx * bx + by * by
        guard lenSq > 0 else { return hypot(px, py) }

        let t = max(0.0, min(1.0, (px * bx + py * by) / lenSq))
        let projX = t * bx
        let projY = t * by
        return hypot(px - projX, py - projY)
    }
}
