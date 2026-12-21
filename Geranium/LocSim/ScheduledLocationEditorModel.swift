//
//  ScheduledLocationEditorModel.swift
//  Andromeda
//
//  State and domain actions for ScheduledLocationEditor.
//

import Combine
import CoreLocation
import Foundation
import MapKit
import UIKit
import AndromedaCore

enum LocationMode: String, CaseIterable, Identifiable {
    case search
    case manual
    case current

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .search: return String(localized: "Search")
        case .manual: return String(localized: "Manual")
        case .current: return String(localized: "Current")
        }
    }
}

struct ScheduledCalculatedRouteOption: Identifiable {
    let id = UUID()
    let index: Int
    let route: MKRoute
    let wgsCoordinates: [CLLocationCoordinate2D]

    var name: String {
        if index == 0 { return String(localized: "Fastest Route") }
        return String(format: String(localized: "Alternative %lld"), index)
    }
}

@MainActor
final class ScheduledLocationEditorModel: ObservableObject {
    let task: ScheduledLocation?
    let existingTasks: [ScheduledLocation]
    let isRunningTask: Bool
    let currentLat: Double
    let currentLong: Double
    let hasActiveLocation: Bool
    let currentAltitude: Double

    @Published var name: String
    @Published var action: ScheduledAction
    @Published var repeatRule: ScheduleRepeatRule
    @Published var time: Date
    @Published var oneOffDate: Date
    @Published var weekdays: Set<Int>
    @Published var latitude: Double
    @Published var longitude: Double
    @Published var hasCoordinate: Bool
    @Published var altitudeText: String

    // Single-point location state
    @Published var locationMode: LocationMode = .search
    @Published var searchText = ""
    @Published var searchResults: [MKMapItem] = []
    @Published var isSearching = false
    @Published var manualLat = ""
    @Published var manualLon = ""
    @Published var manualCRS: CoordinateSystem = .wgs84

    // Scheduled route state (stored strictly in WGS-84)
    let routeStartModel: PlaceInputModel
    let routeEndModel: PlaceInputModel

    @Published var routeTravelMode: TravelMode
    @Published var routeSpeedMultiplier: Double
    @Published var routeDistance: Double
    @Published var routeDuration: TimeInterval
    @Published var routeCoordinates: [CLLocationCoordinate2D]
    @Published var stopOnArrival: Bool

    @Published var calculatedRoutes: [ScheduledCalculatedRouteOption] = []
    @Published var selectedRouteIndex: Int = 0
    @Published var isCalculatingRoute = false
    @Published var routeErrorMessage: String? = nil
    private var routeRequestToken: Int = 0
    private var activeSearch: MKLocalSearch?
    private var searchGeneration: Int = 0

    // Save conflict resolution
    @Published var pendingSaveCandidate: ScheduledLocation? = nil
    @Published var pendingSaveConflicts: [ScheduleConflict] = []
    @Published var pendingSaveSuggestedStart: (hour: Int, minute: Int, oneOffDate: Date?)? = nil
    @Published var showSaveConflictDialog = false

    private var cancellables = Set<AnyCancellable>()

    init(
        task: ScheduledLocation?,
        existingTasks: [ScheduledLocation],
        isRunningTask: Bool = false,
        currentLat: Double,
        currentLong: Double,
        hasActiveLocation: Bool,
        currentAltitude: Double
    ) {
        self.task = task
        self.existingTasks = existingTasks
        self.isRunningTask = isRunningTask
        self.currentLat = currentLat
        self.currentLong = currentLong
        self.hasActiveLocation = hasActiveLocation
        self.currentAltitude = currentAltitude

        let calendar = Calendar.current
        let defaultTime = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: Date()) ?? Date()

        name = task?.name ?? ""
        action = task?.action ?? .setLocation
        repeatRule = task?.repeatRule ?? .daily
        time = task.map {
            calendar.date(bySettingHour: $0.hour, minute: $0.minute, second: 0, of: Date()) ?? defaultTime
        } ?? defaultTime
        oneOffDate = task?.oneOffDate ?? Date().addingTimeInterval(3600)
        weekdays = Set(task?.weekdays ?? [2, 3, 4, 5, 6])
        latitude = task?.latitude ?? (hasActiveLocation ? currentLat : 0)
        longitude = task?.longitude ?? (hasActiveLocation ? currentLong : 0)
        hasCoordinate = task != nil ? task?.action == .setLocation : hasActiveLocation
        altitudeText = String(format: "%.0f", task?.altitude ?? (hasActiveLocation ? currentAltitude : 0))
        manualLat = task != nil ? String(format: "%.6f", task?.latitude ?? 0) : ""
        manualLon = task != nil ? String(format: "%.6f", task?.longitude ?? 0) : ""

        let initialStartCoord: CLLocationCoordinate2D?
        if let sLat = task?.routeStartLat, let sLon = task?.routeStartLon {
            initialStartCoord = CLLocationCoordinate2D(latitude: sLat, longitude: sLon)
        } else {
            initialStartCoord = nil
        }
        let initialEndCoord: CLLocationCoordinate2D?
        if let eLat = task?.routeEndLat, let eLon = task?.routeEndLon {
            initialEndCoord = CLLocationCoordinate2D(latitude: eLat, longitude: eLon)
        } else {
            initialEndCoord = nil
        }

        let startModel = PlaceInputModel(
            name: task?.routeStartName ?? "",
            coordinate: initialStartCoord
        )
        let endModel = PlaceInputModel(
            name: task?.routeEndName ?? "",
            coordinate: initialEndCoord
        )
        routeStartModel = startModel
        routeEndModel = endModel

        let initialMode = task?.resolvedTravelMode ?? .driving
        let initialMult = task?.resolvedSpeedMultiplier ?? 1.0
        let initialDist = task?.routeDistance ?? 0
        let initialDur = task?.routeDuration ?? (initialDist > 0 ? initialDist / SpeedModel.effectiveSpeed(mode: initialMode, speedMultiplier: initialMult) : 0)
        let preloadedCoords: [CLLocationCoordinate2D]
        if let existingTask = task, existingTask.action == .simulateRoute {
            preloadedCoords = ScheduledLocationManager.shared.loadRouteCoordinates(for: existingTask.id)
        } else {
            preloadedCoords = []
        }

        routeTravelMode = initialMode
        routeSpeedMultiplier = initialMult
        routeDistance = initialDist
        routeDuration = initialDur
        routeCoordinates = preloadedCoords
        stopOnArrival = task?.stopOnArrival ?? false

        startModel.objectWillChange
            .merge(with: endModel.objectWillChange)
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    var liveDraftTask: ScheduledLocation {
        buildDraftTask(isEnabledOverride: task?.isEnabled ?? true)
    }

    var liveConflicts: [ScheduleConflict] {
        ScheduleConflictDetector.conflicts(for: liveDraftTask, against: existingTasks)
    }

    var liveSuggestedStart: (hour: Int, minute: Int, oneOffDate: Date?)? {
        guard !liveConflicts.isEmpty else { return nil }
        return ScheduleConflictDetector.suggestedNextStart(for: liveDraftTask, against: existingTasks)
    }

    // MARK: - Single location actions

    /// Cancels any in-flight MapKit search and invalidates its callback.
    func cancelSearch() {
        activeSearch?.cancel()
        activeSearch = nil
        searchGeneration += 1
        isSearching = false
    }

    func performSearch() {
        cancelSearch()
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        if let parsed = CoordTransform.parseCoordinateString(query) {
            let converted = CoordTransform.toWgs84(
                CLLocationCoordinate2D(latitude: parsed.lat, longitude: parsed.lon),
                from: manualCRS
            )
            setCoordinate(converted)
            searchResults = []
            searchText = ""
            return
        }
        let generation = searchGeneration
        isSearching = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        let localSearch = MKLocalSearch(request: request)
        activeSearch = localSearch
        localSearch.start { [weak self] response, _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.searchGeneration == generation else { return }
                self.activeSearch = nil
                self.isSearching = false
                self.searchResults = response?.mapItems ?? []
                if self.searchResults.isEmpty {
                    UIApplication.shared.alert(body: String(
                        format: String(localized: "No results found for '%@'"),
                        query
                    ))
                }
            }
        }
    }

    func selectSearchResult(_ item: MKMapItem) {
        let wgs = CoordTransform.mapToWgs84(item.placemark.coordinate, mode: .current)
        setCoordinate(wgs)
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let placeName = item.name {
            name = placeName
        }
        searchResults = []
        searchText = ""
    }

    func applyManualCoordinate() {
        let latText = manualLat
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let lonText = manualLon
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let lat = Double(latText),
              let lon = Double(lonText),
              (-90...90).contains(lat),
              (-180...180).contains(lon) else {
            UIApplication.shared.alert(body: String(localized: "Enter a valid latitude and longitude."))
            return
        }
        let converted = CoordTransform.toWgs84(
            CLLocationCoordinate2D(latitude: lat, longitude: lon),
            from: manualCRS
        )
        setCoordinate(converted)
    }

    func applyCurrentCoordinate() {
        guard hasActiveLocation else {
            UIApplication.shared.alert(body: String(localized: "No simulated location is active right now."))
            return
        }
        setCoordinate(CLLocationCoordinate2D(latitude: currentLat, longitude: currentLong))
    }

    func setCoordinate(_ coordinate: CLLocationCoordinate2D) {
        cancelSearch()
        latitude = coordinate.latitude
        longitude = coordinate.longitude
        hasCoordinate = true
        manualLat = String(format: "%.6f", coordinate.latitude)
        manualLon = String(format: "%.6f", coordinate.longitude)
        // The manual fields now hold WGS-84 values; avoid re-converting them
        // with the previously selected CRS on the next Apply.
        manualCRS = .wgs84
    }

    // MARK: - Route actions

    func handleRouteEndpointSelection() {
        if routeStartModel.coordinate != nil && routeEndModel.coordinate != nil {
            calculateRoutes()
        }
    }

    func swapRouteEndpoints() {
        routeStartModel.swap(with: routeEndModel)
        if routeStartModel.coordinate != nil && routeEndModel.coordinate != nil {
            calculateRoutes()
        } else {
            calculatedRoutes = []
            routeCoordinates = []
            routeDistance = 0
            routeDuration = 0
        }
    }

    func calculateRoutes() {
        guard let startWgs = routeStartModel.coordinate, let endWgs = routeEndModel.coordinate else { return }
        routeRequestToken += 1
        let token = routeRequestToken
        isCalculatingRoute = true
        routeErrorMessage = nil

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: CoordTransform.wgs84ToMap(startWgs, mode: .current)))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: CoordTransform.wgs84ToMap(endWgs, mode: .current)))
        request.transportType = routeTravelMode.transportType
        request.requestsAlternateRoutes = true

        MKDirections(request: request).calculate { [weak self] response, error in
            Task { @MainActor [weak self] in
                guard let self = self, token == self.routeRequestToken else { return }
                self.isCalculatingRoute = false
                if let error = error {
                    self.calculatedRoutes = []
                    self.routeCoordinates = []
                    self.routeDistance = 0
                    self.routeDuration = 0
                    self.routeErrorMessage = String(format: String(localized: "Route error: %@"), error.localizedDescription)
                    return
                }
                guard let routes = response?.routes, !routes.isEmpty else {
                    self.calculatedRoutes = []
                    self.routeCoordinates = []
                    self.routeDistance = 0
                    self.routeDuration = 0
                    self.routeErrorMessage = String(localized: "No route found")
                    return
                }

                self.calculatedRoutes = routes.enumerated().map { idx, route in
                    let count = route.polyline.pointCount
                    var mapCoords = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: count)
                    route.polyline.getCoordinates(&mapCoords, range: NSRange(location: 0, length: count))
                    let wgsCoords = mapCoords.map { CoordTransform.mapToWgs84($0, mode: .current) }
                    return ScheduledCalculatedRouteOption(index: idx, route: route, wgsCoordinates: wgsCoords)
                }
                self.selectCalculatedRoute(at: 0)
            }
        }
    }

    func selectCalculatedRoute(at index: Int) {
        guard index >= 0, index < calculatedRoutes.count else { return }
        selectedRouteIndex = index
        let option = calculatedRoutes[index]
        routeCoordinates = option.wgsCoordinates
        routeDistance = option.route.distance
        updateDurationForCurrentSpeed()
    }

    func updateDurationForCurrentSpeed() {
        let effectiveSpeed = SpeedModel.effectiveSpeed(mode: routeTravelMode, speedMultiplier: routeSpeedMultiplier)
        if routeDistance > 0 {
            routeDuration = max(routeDistance / effectiveSpeed, 1.0)
        } else {
            routeDuration = 0
        }
    }

    // MARK: - Draft

    func buildDraftTask(isEnabledOverride: Bool) -> ScheduledLocation {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = task ?? ScheduledLocation(name: "")
        updated.isEnabled = isEnabledOverride

        switch action {
        case .setLocation:
            updated.name = trimmedName.isEmpty ? String(localized: "Scheduled Location") : trimmedName
        case .simulateRoute:
            if trimmedName.isEmpty {
                if !routeStartModel.name.isEmpty && !routeEndModel.name.isEmpty {
                    updated.name = "\(routeStartModel.name) → \(routeEndModel.name)"
                } else {
                    updated.name = String(localized: "Scheduled Route")
                }
            } else {
                updated.name = trimmedName
            }
        case .stopSimulation:
            updated.name = trimmedName.isEmpty ? String(localized: "Stop Simulation") : trimmedName
        }

        updated.action = action
        updated.altitude = Double(altitudeText) ?? 0

        if action == .setLocation {
            updated.latitude = latitude
            updated.longitude = longitude
        } else if action == .simulateRoute {
            updated.routeStartName = routeStartModel.name.isEmpty ? String(localized: "Start") : routeStartModel.name
            updated.routeStartLat = routeStartModel.coordinate?.latitude
            updated.routeStartLon = routeStartModel.coordinate?.longitude
            updated.routeEndName = routeEndModel.name.isEmpty ? String(localized: "Destination") : routeEndModel.name
            updated.routeEndLat = routeEndModel.coordinate?.latitude
            updated.routeEndLon = routeEndModel.coordinate?.longitude
            updated.routeTravelMode = routeTravelMode.rawValue
            updated.routeSpeedMultiplier = routeSpeedMultiplier
            updated.routeDistance = routeDistance
            let effectiveSpeed = SpeedModel.effectiveSpeed(mode: routeTravelMode, speedMultiplier: routeSpeedMultiplier)
            updated.routeDuration = max(routeDuration > 0 ? routeDuration : (routeDistance / effectiveSpeed), 1.0)
            updated.stopOnArrival = stopOnArrival
        }

        updated.repeatRule = repeatRule
        let calendar = Calendar.current
        let components = calendar.dateComponents([.hour, .minute], from: time)
        updated.hour = components.hour ?? 8
        updated.minute = components.minute ?? 0
        updated.weekdays = Array(weekdays).sorted()

        if repeatRule == .once {
            let oneOffComponents = calendar.dateComponents([.hour, .minute], from: oneOffDate)
            updated.hour = oneOffComponents.hour ?? updated.hour
            updated.minute = oneOffComponents.minute ?? updated.minute
            updated.oneOffDate = oneOffDate
        } else {
            updated.oneOffDate = nil
        }
        return updated
    }
}
