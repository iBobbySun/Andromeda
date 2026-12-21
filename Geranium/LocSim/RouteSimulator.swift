//
//  RouteSimulator.swift
//  Andromeda
//
//  Route simulation - moves location along a real route with background support
//

import Foundation
import CoreLocation
import MapKit
import UIKit
import AndromedaCore

class RouteOption: Identifiable, ObservableObject {
    let id = UUID()
    let route: MKRoute
    let index: Int

    var name: String {
        if index == 0 { return String(localized: "Fastest Route") }
        return String(localized: "Alternative \(index)")
    }

    var distanceText: String {
        if route.distance >= 1000 {
            return String(format: "%.1f km", route.distance / 1000)
        }
        return String(format: "%.0f m", route.distance)
    }

    var etaText: String {
        let minutes = Int(route.expectedTravelTime / 60)
        if minutes > 60 {
            let hours = minutes / 60
            let rem = minutes % 60
            return "\(hours)h \(rem)m"
        }
        return "\(minutes) min"
    }

    init(route: MKRoute, index: Int) {
        self.route = route
        self.index = index
    }
}

class RouteSimulator: NSObject, ObservableObject {
    @Published var isSimulating: Bool = false
    @Published var isPaused: Bool = false
    @Published var currentPointIndex: Int = 0
    @Published var totalPoints: Int = 0
    @Published var routePolyline: MKPolyline? = nil
    /// Display position on MKMapView (converted from WGS-84 to map coordinates in Mainland China).
    @Published var currentPosition: CLLocationCoordinate2D? = nil
    @Published var progress: Double = 0.0
    @Published var isCalculatingRoute: Bool = false
    @Published var estimatedTime: String = ""
    @Published var travelMode: TravelMode = .driving

    @Published var availableRoutes: [RouteOption] = []
    @Published var allRoutePolylines: [MKPolyline] = []
    @Published var selectedRouteIndex: Int = 0

    @Published var currentRouteName: String = ""
    @Published var currentRouteSource: RouteSourceType = .appleMaps
    @Published var currentRouteDistance: Double = 0.0
    @Published var hasLoadedRoute: Bool = false
    @Published var polylineVersion: Int = 0

    /// Un-interpolated WGS-84 vertices for saving & re-interpolating.
    private var rawWgs84Coordinates: [CLLocationCoordinate2D] = []
    /// Interpolated WGS-84 simulation points.
    private var routePoints: [CLLocationCoordinate2D] = []
    @Published private(set) var speedMultiplier: Double = 1.0
    private let updateInterval: TimeInterval = 1.0
    private let playback = RoutePlaybackService()

    override init() {
        super.init()
        playback.onLocation = { [weak self] wgsCoordinate in
            let displayCoord = CoordTransform.wgs84ToMap(wgsCoordinate, mode: .current)
            let update: () -> Void = { [weak self] in
                self?.currentPosition = displayCoord
            }
            if Thread.isMainThread {
                update()
            } else {
                DispatchQueue.main.async(execute: update)
            }
        }
        playback.onProgress = { [weak self] index, totalPoints, progress in
            let update = { [weak self] in
                guard let self = self else { return }
                self.currentPointIndex = index
                self.totalPoints = totalPoints
                self.progress = progress
            }
            if Thread.isMainThread {
                update()
            } else {
                DispatchQueue.main.async(execute: update)
            }
        }
        playback.onFinished = { [weak self] in
            guard let self = self else { return }
            self.isSimulating = false
            self.isPaused = false
            self.progress = 1.0
        }
    }

    func calculateRoutes(
        from start: CLLocationCoordinate2D,
        to end: CLLocationCoordinate2D,
        mode: TravelMode,
        speedMult: Double,
        routeName: String = "",
        completion: @escaping (Bool, String?) -> Void
    ) {
        isCalculatingRoute = true
        travelMode = mode
        speedMultiplier = speedMult

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: end))
        request.transportType = mode.transportType
        request.requestsAlternateRoutes = true

        let directions = MKDirections(request: request)
        directions.calculate { [weak self] response, error in
            DispatchQueue.main.async {
                self?.isCalculatingRoute = false
                if let error = error {
                    completion(false, String(localized: "Route error: \(error.localizedDescription)"))
                    return
                }
                guard let routes = response?.routes, !routes.isEmpty else {
                    completion(false, String(localized: "No route found"))
                    return
                }
                self?.currentRouteName = routeName
                self?.availableRoutes = routes.enumerated().map { RouteOption(route: $0.element, index: $0.offset) }
                self?.allRoutePolylines = routes.map { $0.polyline }
                self?.selectRoute(at: 0)
                completion(true, nil)
            }
        }
    }

    func selectRoute(at index: Int) {
        guard index < availableRoutes.count else { return }
        selectedRouteIndex = index
        let route = availableRoutes[index].route

        let pointCount = route.polyline.pointCount
        var mapCoords = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: pointCount)
        route.polyline.getCoordinates(&mapCoords, range: NSRange(location: 0, length: pointCount))

        // Convert Apple Maps coordinates to WGS-84 internally (zero shift outside Mainland China)
        rawWgs84Coordinates = mapCoords.map { CoordTransform.mapToWgs84($0, mode: .current) }
        currentRouteSource = .appleMaps
        currentRouteDistance = route.distance
        routePolyline = route.polyline

        recalculateInterpolation(distanceOverride: route.distance)
        hasLoadedRoute = !routePoints.isEmpty
        polylineVersion += 1
    }

    func loadGPXRoute(
        coords: [CLLocationCoordinate2D],
        sourceCRS: CoordinateSystem,
        name: String,
        mode: TravelMode,
        speedMult: Double
    ) {
        guard coords.count >= 2 else { return }
        travelMode = mode
        speedMultiplier = speedMult

        let wgsCoords = coords.map { CoordTransform.toWgs84($0, from: sourceCRS) }
        applyWgs84Route(
            wgsCoords: wgsCoords,
            name: name,
            sourceType: .gpx,
            mode: mode,
            speedMult: speedMult
        )
    }

    func loadSavedRoute(_ saved: SavedRoute, speedMultOverride: Double? = nil) {
        let wgsCoords = saved.clCoordinates
        guard wgsCoords.count >= 2 else { return }

        let mode = saved.resolvedTravelMode
        let mult = speedMultOverride ?? saved.speedMultiplier
        applyWgs84Route(
            wgsCoords: wgsCoords,
            name: saved.name,
            sourceType: saved.sourceType,
            mode: mode,
            speedMult: mult
        )
    }

    func loadScheduledRoute(
        wgsCoords: [CLLocationCoordinate2D],
        name: String,
        mode: TravelMode,
        speedMult: Double
    ) {
        guard wgsCoords.count >= 2 else { return }
        applyWgs84Route(
            wgsCoords: wgsCoords,
            name: name,
            sourceType: .appleMaps,
            mode: mode,
            speedMult: SpeedModel.clampedMultiplier(speedMult)
        )
    }

    private func applyWgs84Route(
        wgsCoords: [CLLocationCoordinate2D],
        name: String,
        sourceType: RouteSourceType,
        mode: TravelMode,
        speedMult: Double
    ) {
        rawWgs84Coordinates = wgsCoords
        travelMode = mode
        speedMultiplier = speedMult
        currentRouteName = name
        currentRouteSource = sourceType

        let totalDistance = totalDistanceMeters(of: wgsCoords)
        currentRouteDistance = totalDistance

        var displayCoords = wgsCoords.map { CoordTransform.wgs84ToMap($0, mode: .current) }
        let polyline = MKPolyline(coordinates: &displayCoords, count: displayCoords.count)

        availableRoutes = []
        selectedRouteIndex = 0
        allRoutePolylines = [polyline]
        routePolyline = polyline

        recalculateInterpolation(distanceOverride: totalDistance)
        hasLoadedRoute = !routePoints.isEmpty
        polylineVersion += 1
    }

    func updateSpeedAndMode(mode: TravelMode, speedMult: Double) {
        guard !isSimulating else { return }
        travelMode = mode
        speedMultiplier = speedMult
        guard !rawWgs84Coordinates.isEmpty else { return }
        recalculateInterpolation(distanceOverride: currentRouteDistance > 0 ? currentRouteDistance : nil)
    }

    func makeSavedRoute(name: String, startName: String, endName: String) -> SavedRoute? {
        guard rawWgs84Coordinates.count >= 2 else { return nil }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? (currentRouteName.isEmpty ? String(localized: "Saved Route") : currentRouteName) : trimmedName
        let dist = currentRouteDistance > 0 ? currentRouteDistance : totalDistanceMeters(of: rawWgs84Coordinates)

        return SavedRoute(
            name: finalName,
            startName: startName,
            endName: endName,
            sourceType: currentRouteSource,
            travelMode: travelMode.rawValue,
            speedMultiplier: speedMultiplier,
            distance: dist,
            coordinates: rawWgs84Coordinates.map { CodableCoordinate($0) }
        )
    }

    private func recalculateInterpolation(distanceOverride: Double? = nil) {
        let effectiveSpeed = SpeedModel.effectiveSpeed(mode: travelMode, speedMultiplier: speedMultiplier)
        routePoints = RouteInterpolator.interpolateRoute(coords: rawWgs84Coordinates, speed: effectiveSpeed, interval: updateInterval)
        totalPoints = routePoints.count

        let totalDistance = distanceOverride ?? totalDistanceMeters(of: rawWgs84Coordinates)
        let timeSeconds = totalDistance / effectiveSpeed
        let minutes = Int(timeSeconds / 60)
        let seconds = Int(timeSeconds) % 60
        estimatedTime = minutes > 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m \(seconds)s"
    }

    private func totalDistanceMeters(of coords: [CLLocationCoordinate2D]) -> Double {
        RouteInterpolator.totalDistance(of: coords)
    }

    func startSimulation(altitude: Double = 0.0) {
        guard !routePoints.isEmpty else { return }
        currentPointIndex = 0
        isSimulating = true
        isPaused = false
        progress = 0.0
        playback.start(points: routePoints, altitude: altitude)
    }

    func togglePause() {
        guard isSimulating else { return }
        isPaused = playback.togglePause()
    }

    func clearRoute() {
        guard !isSimulating else { return }
        currentPointIndex = 0
        totalPoints = 0
        progress = 0.0
        rawWgs84Coordinates = []
        routePoints = []
        routePolyline = nil
        allRoutePolylines = []
        availableRoutes = []
        selectedRouteIndex = 0
        currentPosition = nil
        estimatedTime = ""
        currentRouteName = ""
        currentRouteDistance = 0.0
        hasLoadedRoute = false
        polylineVersion += 1
    }

    func stopSimulation() {
        playback.stop()
        isSimulating = false
        isPaused = false
        currentPointIndex = 0
        progress = 0.0
        currentPosition = nil
    }
}
