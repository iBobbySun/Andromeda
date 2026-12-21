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

enum TravelMode: String, CaseIterable {
    case walking = "Walking"
    case cycling = "Cycling"
    case driving = "Driving"

    var localizedName: String {
        switch self {
        case .walking: return String(localized: "Walking")
        case .cycling: return String(localized: "Cycling")
        case .driving: return String(localized: "Driving")
        }
    }

    var speed: Double { // meters per second
        switch self {
        case .walking: return 5.0 / 3.6   // 5 km/h
        case .cycling: return 20.0 / 3.6  // 20 km/h
        case .driving: return 50.0 / 3.6  // 50 km/h
        }
    }

    func formattedSpeed(multiplier: Double) -> String {
        let kmh = speed * multiplier * 3.6
        if self == .walking && abs(kmh - kmh.rounded()) > 0.05 {
            return String(format: "%.1f km/h", kmh)
        }
        return "\(Int(kmh.rounded())) km/h"
    }

    var icon: String {
        switch self {
        case .walking: return "figure.walk"
        case .cycling: return "bicycle"
        case .driving: return "car.fill"
        }
    }

    var transportType: MKDirectionsTransportType {
        switch self {
        case .walking: return .walking
        case .cycling: return .walking
        case .driving: return .automobile
        }
    }
}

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

class RouteSimulator: NSObject, ObservableObject, CLLocationManagerDelegate {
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
    private var timer: Timer? = nil
    private var altitude: Double = 0.0
    @Published private(set) var speedMultiplier: Double = 1.0
    private let updateInterval: TimeInterval = 1.0

    // Background handling
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private let locationManager = CLLocationManager()

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.showsBackgroundLocationIndicator = true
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
            speedMult: min(max(speedMult, 0.1), 10.0)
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
        let effectiveSpeed = max(travelMode.speed * speedMultiplier, 0.1)
        routePoints = interpolateRoute(coords: rawWgs84Coordinates, speed: effectiveSpeed, interval: updateInterval)
        totalPoints = routePoints.count

        let totalDistance = distanceOverride ?? totalDistanceMeters(of: rawWgs84Coordinates)
        let timeSeconds = totalDistance / effectiveSpeed
        let minutes = Int(timeSeconds / 60)
        let seconds = Int(timeSeconds) % 60
        estimatedTime = minutes > 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m \(seconds)s"
    }

    private func totalDistanceMeters(of coords: [CLLocationCoordinate2D]) -> Double {
        guard coords.count >= 2 else { return 0 }
        var total = 0.0
        for i in 1..<coords.count {
            total += distanceBetween(coords[i - 1], coords[i])
        }
        return total
    }

    private func interpolateRoute(coords: [CLLocationCoordinate2D], speed: Double, interval: TimeInterval) -> [CLLocationCoordinate2D] {
        guard coords.count >= 2 else { return coords }
        let stepDistance = speed * interval
        var result: [CLLocationCoordinate2D] = [coords[0]]
        var remainingDistance: Double = 0.0

        for i in 1..<coords.count {
            let from = coords[i - 1]; let to = coords[i]
            let segmentDistance = distanceBetween(from, to)
            guard segmentDistance > 0 else { continue }
            var coveredInSegment = remainingDistance > 0 ? -remainingDistance : 0.0

            while coveredInSegment + stepDistance <= segmentDistance {
                coveredInSegment += stepDistance
                let fraction = coveredInSegment / segmentDistance
                let lat = from.latitude + (to.latitude - from.latitude) * fraction
                let lng = from.longitude + (to.longitude - from.longitude) * fraction
                result.append(CLLocationCoordinate2D(latitude: lat, longitude: lng))
            }
            remainingDistance = segmentDistance - coveredInSegment
        }
        if let last = coords.last { result.append(last) }
        return result
    }

    private func distanceBetween(_ c1: CLLocationCoordinate2D, _ c2: CLLocationCoordinate2D) -> Double {
        return CLLocation(latitude: c1.latitude, longitude: c1.longitude)
            .distance(from: CLLocation(latitude: c2.latitude, longitude: c2.longitude))
    }

    func startSimulation(altitude: Double = 0.0) {
        guard !routePoints.isEmpty else { return }
        timer?.invalidate()
        timer = nil
        self.altitude = altitude
        currentPointIndex = 0
        isSimulating = true
        isPaused = false
        progress = 0.0

        // Request "Always" authorization for background
        locationManager.requestAlwaysAuthorization()
        locationManager.startUpdatingLocation()

        startBackgroundTask()
        updateLocation(at: 0)

        timer = Timer.scheduledTimer(withTimeInterval: updateInterval, repeats: true) { [weak self] _ in
            self?.advanceToNextPoint()
        }
        RunLoop.current.add(timer!, forMode: .common)
    }

    func togglePause() {
        if isPaused {
            isPaused = false
            startBackgroundTask()
            timer = Timer.scheduledTimer(withTimeInterval: updateInterval, repeats: true) { [weak self] _ in
                self?.advanceToNextPoint()
            }
            RunLoop.current.add(timer!, forMode: .common)
        } else {
            isPaused = true
            timer?.invalidate()
            timer = nil
            endBackgroundTask()
        }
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
        timer?.invalidate()
        timer = nil
        isSimulating = false
        isPaused = false
        currentPointIndex = 0
        progress = 0.0
        currentPosition = nil
        locationManager.stopUpdatingLocation()
        endBackgroundTask()
        LocSimManager.stopLocSim()
    }

    private func advanceToNextPoint() {
        currentPointIndex += 1

        if currentPointIndex >= routePoints.count {
            // Route completed!
            // We STOP the timer but do NOT call stopLocSim()
            // This keeps the user's location fixed at the destination.
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.timer?.invalidate()
                self.timer = nil
                self.isSimulating = false // UI shows it's finished
                self.isPaused = false
                self.progress = 1.0
                self.endBackgroundTask()
                self.locationManager.stopUpdatingLocation()
                // IMPORTANT: We do NOT call LocSimManager.stopLocSim() here
                // so the fake location stays at the last point.
            }
            return
        }

        updateLocation(at: currentPointIndex)

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.progress = Double(self.currentPointIndex) / Double(max(self.totalPoints - 1, 1))
        }
    }

    private func updateLocation(at index: Int) {
        guard index < routePoints.count else { return }
        var wgsCoord = routePoints[index]

        // MARK: - Human-like Realism
        // Add tiny random jitter (0.5 - 1.5 meters) to look less "robotic"
        let latJitter = Double.random(in: -0.00001...0.00001)
        let lngJitter = Double.random(in: -0.00001...0.00001)
        wgsCoord.latitude += latJitter
        wgsCoord.longitude += lngJitter

        let displayCoord = CoordTransform.wgs84ToMap(wgsCoord, mode: .current)
        DispatchQueue.main.async { [weak self] in
            self?.currentPosition = displayCoord
        }

        let location = CLLocation(
            coordinate: wgsCoord,
            altitude: altitude + Double.random(in: -0.5...0.5),
            horizontalAccuracy: Double.random(in: 3.0...6.0),
            verticalAccuracy: 5,
            timestamp: Date()
        )
        LocSimManager.startLocSim(location: location)
    }

    // MARK: - Background Task Management
    private func startBackgroundTask() {
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "RouteSimulation") { [weak self] in
            self?.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        if backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTask)
            backgroundTask = .invalid
        }
    }
}
