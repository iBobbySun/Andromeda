//  Andromeda LocSim - Route Extension
//  Created by son3ra1n.

import SwiftUI
import MapKit
import AlertKit
import AndromedaCore

struct RouteSimSheet: View {
    @ObservedObject var routeSimulator: RouteSimulator
    @Binding var mapRegion: MKCoordinateRegion?
    @Binding var isPresented: Bool

    @ObservedObject private var savedRouteManager = SavedRouteManager.shared
    @ObservedObject private var scheduleManager = ScheduledLocationManager.shared

    @StateObject private var startPlace = PlaceInputModel()
    @StateObject private var endPlace = PlaceInputModel()
    @State private var selectedMode: TravelMode = .driving
    @State private var routeReady: Bool = false
    @State private var ignoredStartSelectionVersion: Int? = nil
    @State private var ignoredEndSelectionVersion: Int? = nil
    @State private var speedMultiplier: Double = 1.0

    // GPX CRS selection
    @State private var pendingGPXCoords: [CLLocationCoordinate2D] = []
    @State private var pendingGPXName: String = ""
    @State private var showGPXCRSDialog: Bool = false

    // Save route
    @State private var saveRouteName: String = ""

    // Consolidated modal sheet state (avoids multi-.sheet conflicts on iOS 15/16)
    @State private var activeSheet: RouteSheetModal? = nil

    private enum RouteSheetModal: Identifiable {
        case gpxPicker
        case saveRoute
        case savedRoutes
        case favoriteLocation(FavoritePickerTarget)

        var id: String {
            switch self {
            case .gpxPicker: return "gpxPicker"
            case .saveRoute: return "saveRoute"
            case .savedRoutes: return "savedRoutes"
            case .favoriteLocation(let target): return "favorite_\(target.rawValue)"
            }
        }
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    if routeSimulator.isSimulating {
                        RouteSimSimulationStatusCard(
                            routeSimulator: routeSimulator,
                            selectedMode: selectedMode,
                            onStop: {
                                routeSimulator.stopSimulation()
                                routeReady = routeSimulator.hasLoadedRoute
                                AlertKitAPI.present(
                                    title: String(localized: "Route Stopped"),
                                    icon: .done,
                                    style: .iOS17AppleMusic,
                                    haptic: .success
                                )
                            },
                            onPrepareSave: prepareSaveRoute
                        )
                    } else {
                        if let activeScheduled = scheduleManager.daemonStatus?.activeRoute {
                            RouteSimScheduledStatusCard(
                                active: activeScheduled,
                                scheduleManager: scheduleManager,
                                onStop: { stopScheduledRoute(activeScheduled) }
                            )
                        }

                        // MARK: - Start Point
                        PlacePicker(
                            title: String(localized: "Start Point"),
                            icon: "play.circle.fill",
                            tint: .green,
                            defaultName: String(localized: "Selected"),
                            model: startPlace,
                            onPickFavorite: { activeSheet = .favoriteLocation(.start) }
                        )
                        .textFieldStyle(.roundedBorder)
                        .padding(12)
                        .background(.ultraThinMaterial)
                        .cornerRadius(16)
                        .padding(.horizontal)

                        Image(systemName: "arrow.down.circle.fill")
                            .font(.title2)
                            .foregroundColor(.accentColor)

                        // MARK: - End Point (Destination)
                        PlacePicker(
                            title: String(localized: "Destination"),
                            icon: "flag.checkered.circle.fill",
                            tint: .red,
                            defaultName: String(localized: "Selected"),
                            model: endPlace,
                            onPickFavorite: { activeSheet = .favoriteLocation(.end) }
                        )
                        .textFieldStyle(.roundedBorder)
                        .padding(12)
                        .background(.ultraThinMaterial)
                        .cornerRadius(16)
                        .padding(.horizontal)

                        // MARK: - Travel Mode
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Travel Mode")
                                .font(.headline)
                                .padding(.horizontal)

                            HStack(spacing: 12) {
                                ForEach(TravelMode.allCases, id: \.self) { mode in
                                    Button(action: {
                                        selectedMode = mode
                                        if routeSimulator.currentRouteSource == .gpx || (routeReady && routeSimulator.availableRoutes.isEmpty) {
                                            routeSimulator.updateSpeedAndMode(mode: mode, speedMult: speedMultiplier)
                                        } else {
                                            routeReady = false
                                        }
                                    }) {
                                        VStack(spacing: 4) {
                                            Image(systemName: mode.icon)
                                                .font(.title2)
                                            Text(mode.localizedName)
                                                .font(.caption)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12)
                                                .fill(selectedMode == mode ?
                                                      Color.accentColor.opacity(0.2) :
                                                      Color(UIColor.secondarySystemBackground))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12)
                                                .stroke(selectedMode == mode ?
                                                        Color.accentColor : Color.clear, lineWidth: 2)
                                        )
                                    }
                                    .foregroundColor(selectedMode == mode ? .accentColor : .primary)
                                }
                            }
                            .padding(.horizontal)
                        }

                        // MARK: - Speed Multiplier
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Speed")
                                    .font(.headline)
                                Spacer()
                                Text("\(String(format: "%.1f", speedMultiplier))x (\(formattedSpeed))")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal)

                            Slider(value: $speedMultiplier, in: 0.1...10.0, step: 0.1)
                                .padding(.horizontal)
                                .onChange(of: speedMultiplier) { newSpeed in
                                    if routeSimulator.hasLoadedRoute {
                                        routeSimulator.updateSpeedAndMode(mode: selectedMode, speedMult: newSpeed)
                                    } else {
                                        routeReady = false
                                    }
                                }
                        }

                        // MARK: - Calculate Button
                        Button(action: calculateRoute) {
                            HStack {
                                if routeSimulator.isCalculatingRoute {
                                    ProgressView()
                                        .scaleEffect(0.8)
                                        .tint(.white)
                                } else {
                                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill")
                                }
                                Text(routeSimulator.isCalculatingRoute ? String(localized: "Calculating...") : String(localized: "Calculate Routes"))
                            }
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(
                                RoundedRectangle(cornerRadius: 14)
                                    .fill((startPlace.coordinate != nil && endPlace.coordinate != nil) ?
                                          Color.indigo : Color.gray)
                            )
                            .foregroundColor(.white)
                            .font(.headline)
                        }
                        .disabled(startPlace.coordinate == nil || endPlace.coordinate == nil || routeSimulator.isCalculatingRoute)
                        .padding(.horizontal)

                        // MARK: - Route Ready (Apple Maps or GPX / Saved)
                        if routeReady && routeSimulator.hasLoadedRoute {
                            VStack(alignment: .leading, spacing: 10) {
                                if !routeSimulator.availableRoutes.isEmpty {
                                    HStack {
                                        Image(systemName: "map.fill")
                                            .foregroundColor(.accentColor)
                                        Text("Select Route")
                                            .font(.headline)
                                        Spacer()
                                        Text("\(routeSimulator.availableRoutes.count) \(String(localized: "route(s)"))")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    .padding(.horizontal)

                                    ForEach(Array(routeSimulator.availableRoutes.enumerated()), id: \.element.id) { idx, option in
                                        RouteSimOptionCard(
                                            option: option,
                                            index: idx,
                                            isSelected: routeSimulator.selectedRouteIndex == idx,
                                            speedMultiplier: speedMultiplier,
                                            estimatedTime: routeSimulator.estimatedTime,
                                            onSelect: {
                                                routeSimulator.selectRoute(at: idx)
                                                showRouteOnMap()
                                            }
                                        )
                                    }
                                } else {
                                    RouteSimLoadedSummaryCard(routeSimulator: routeSimulator)
                                }

                                // Start & Save buttons
                                HStack(spacing: 12) {
                                    Button(action: startRoute) {
                                        HStack {
                                            Image(systemName: "play.fill")
                                            Text("Start Route Simulation")
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding()
                                        .background(
                                            RoundedRectangle(cornerRadius: 14)
                                                .fill(Color.green)
                                        )
                                        .foregroundColor(.white)
                                        .font(.headline)
                                    }

                                    Button(action: prepareSaveRoute) {
                                        HStack(spacing: 6) {
                                            Image(systemName: "star.fill")
                                            Text("Favorite")
                                        }
                                        .padding(.horizontal, 18)
                                        .padding(.vertical, 16)
                                        .background(
                                            RoundedRectangle(cornerRadius: 14)
                                                .fill(Color.orange)
                                        )
                                        .foregroundColor(.white)
                                        .font(.headline)
                                    }
                                }
                                .padding(.horizontal)

                                if !routeSimulator.isSimulating {
                                    Button(action: {
                                        routeSimulator.clearRoute()
                                        routeReady = false
                                        AlertKitAPI.present(
                                            title: String(localized: "Route Cleared"),
                                            icon: .done,
                                            style: .iOS17AppleMusic,
                                            haptic: .success
                                        )
                                    }) {
                                        HStack(spacing: 6) {
                                            Image(systemName: "xmark.circle.fill")
                                            Text("Clear Route")
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(
                                            RoundedRectangle(cornerRadius: 14)
                                                .fill(Color.red.opacity(0.14))
                                        )
                                        .foregroundColor(.red)
                                        .font(.subheadline.weight(.semibold))
                                    }
                                    .padding(.horizontal)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical)
            }
            .navigationTitle("Andromeda Navigation")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if routeSimulator.hasLoadedRoute {
                    routeReady = true
                    selectedMode = routeSimulator.travelMode
                    speedMultiplier = SpeedModel.clampedMultiplier(routeSimulator.speedMultiplier)
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") {
                        isPresented = false
                    }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if routeSimulator.isSimulating {
                        Button(action: {
                            routeSimulator.stopSimulation()
                            routeReady = routeSimulator.hasLoadedRoute
                        }) {
                            Image(systemName: "stop.circle.fill")
                                .foregroundColor(.red)
                                .font(.title3)
                        }
                    } else {
                        Button(action: { activeSheet = .savedRoutes }) {
                            Image(systemName: "star.circle.fill")
                                .foregroundColor(.orange)
                                .font(.title3)
                        }

                        Button(action: { activeSheet = .gpxPicker }) {
                            Image(systemName: "doc.badge.plus")
                                .foregroundColor(.indigo)
                                .font(.title3)
                        }
                    }
                }
            }
            .onChange(of: startPlace.selectionVersion) { newValue in
                if ignoredStartSelectionVersion == newValue {
                    ignoredStartSelectionVersion = nil
                } else {
                    routeReady = false
                }
            }
            .onChange(of: endPlace.selectionVersion) { newValue in
                if ignoredEndSelectionVersion == newValue {
                    ignoredEndSelectionVersion = nil
                } else {
                    routeReady = false
                }
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .gpxPicker:
                    GPXDocumentPicker { url in
                        guard let result = GPXParser.parse(url: url), !result.isEmpty else {
                            UIApplication.shared.alert(body: String(localized: "Failed to parse GPX file or file is empty."))
                            return
                        }

                        let coords = result.allCoordinates
                        if coords.count >= 2 {
                            let baseName = url.deletingPathExtension().lastPathComponent
                            pendingGPXCoords = coords
                            pendingGPXName = baseName.isEmpty ? result.name : baseName
                            showGPXCRSDialog = true
                        } else {
                            UIApplication.shared.alert(body: String(localized: "GPX file must contain at least 2 points."))
                        }
                    }
                case .saveRoute:
                    RouteSimSaveRouteSheet(
                        saveRouteName: $saveRouteName,
                        distanceText: formattedDistance(routeSimulator.currentRouteDistance),
                        travelMode: routeSimulator.travelMode,
                        onCommit: commitSaveRoute,
                        onCancel: { activeSheet = nil }
                    )
                case .savedRoutes:
                    SavedRoutesPickerSheet(
                        onPickRoute: { saved in
                            routeSimulator.loadSavedRoute(saved)
                            selectedMode = saved.resolvedTravelMode
                            speedMultiplier = SpeedModel.clampedMultiplier(saved.speedMultiplier)
                            if let first = saved.coordinates.first {
                                ignoredStartSelectionVersion = startPlace.selectionVersion + 1
                                startPlace.select(coordinate: first.clCoordinate, name: saved.startName)
                            } else {
                                startPlace.name = saved.startName
                            }
                            if let last = saved.coordinates.last {
                                ignoredEndSelectionVersion = endPlace.selectionVersion + 1
                                endPlace.select(coordinate: last.clCoordinate, name: saved.endName)
                            } else {
                                endPlace.name = saved.endName
                            }
                            routeReady = true
                            activeSheet = nil
                            showRouteOnMap()
                            AlertKitAPI.present(
                                title: saved.name,
                                icon: .done,
                                style: .iOS17AppleMusic,
                                haptic: .success
                            )
                        },
                        onClose: {
                            activeSheet = nil
                        }
                    )
                case .favoriteLocation(let target):
                    FavoriteLocationPickerSheet(
                        title: target == .start ? String(localized: "Select Start Point") : String(localized: "Select Destination"),
                        accentColor: target == .start ? .green : .red
                    ) { item in
                        selectFavoriteLocation(item, target: target)
                    }
                }
            }
            .confirmationDialog(
                String(localized: "Select GPX Coordinate System"),
                isPresented: $showGPXCRSDialog,
                titleVisibility: .visible
            ) {
                Button(CoordinateSystem.wgs84.localizedDisplayName) {
                    applyPendingGPX(crs: .wgs84)
                }
                Button(CoordinateSystem.gcj02.localizedDisplayName) {
                    applyPendingGPX(crs: .gcj02)
                }
                Button(CoordinateSystem.bd09.localizedDisplayName) {
                    applyPendingGPX(crs: .bd09)
                }
                Button("Cancel", role: .cancel) {
                    pendingGPXCoords = []
                }
            } message: {
                Text("Standard GPX uses WGS-84. Choose GCJ-02 or BD-09 only if exported directly from Amap/Tencent or Baidu Maps.")
            }
        }
    }

    // MARK: - Computed
    private var formattedSpeed: String {
        selectedMode.formattedSpeed(multiplier: speedMultiplier)
    }

    private func formattedDistance(_ meters: Double) -> String {
        if meters >= 1000 {
            return String(format: "%.1f km", meters / 1000.0)
        }
        return String(format: "%.0f m", meters)
    }

    // MARK: - Actions
    private func selectFavoriteLocation(_ item: SavedLocationItem, target: FavoritePickerTarget) {
        let place = target == .start ? startPlace : endPlace
        place.select(
            coordinate: CLLocationCoordinate2D(latitude: item.lat, longitude: item.long),
            name: item.name
        )
        routeReady = false
    }

    private func calculateRoute() {
        guard let startWgs = startPlace.coordinate, let endWgs = endPlace.coordinate else { return }
        let start = CoordTransform.wgs84ToMap(startWgs, mode: .current)
        let end = CoordTransform.wgs84ToMap(endWgs, mode: .current)
        let defaultName = "\(startPlace.name) → \(endPlace.name)"

        routeSimulator.calculateRoutes(
            from: start,
            to: end,
            mode: selectedMode,
            speedMult: speedMultiplier,
            routeName: defaultName
        ) { success, error in
            if success {
                routeReady = true
                showRouteOnMap()
            } else {
                UIApplication.shared.alert(body: error ?? String(localized: "Failed to calculate route"))
            }
        }
    }

    private func applyPendingGPX(crs: CoordinateSystem) {
        guard pendingGPXCoords.count >= 2 else { return }
        routeSimulator.loadGPXRoute(
            coords: pendingGPXCoords,
            sourceCRS: crs,
            name: pendingGPXName,
            mode: selectedMode,
            speedMult: speedMultiplier
        )
        if let first = pendingGPXCoords.first {
            let firstWgs = CoordTransform.toWgs84(first, from: crs)
            ignoredStartSelectionVersion = startPlace.selectionVersion + 1
            startPlace.select(coordinate: firstWgs, name: pendingGPXName)
        }
        if let last = pendingGPXCoords.last {
            let lastWgs = CoordTransform.toWgs84(last, from: crs)
            ignoredEndSelectionVersion = endPlace.selectionVersion + 1
            endPlace.select(
                coordinate: lastWgs,
                name: "\(pendingGPXCoords.count) \(String(localized: "pts"))"
            )
        }
        routeReady = true
        showRouteOnMap()

        AlertKitAPI.present(
            title: String(localized: "GPX Loaded!"),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
        pendingGPXCoords = []
    }

    private func stopScheduledRoute(_ active: ScheduledLocationManager.ActiveDaemonRoute) {
        if let uuid = UUID(uuidString: active.taskID) {
            let coords = scheduleManager.loadRouteCoordinates(for: uuid)
            if coords.count >= 2 {
                routeSimulator.loadScheduledRoute(
                    wgsCoords: coords,
                    name: active.taskName.isEmpty ? String(localized: "Scheduled Route") : active.taskName,
                    mode: active.resolvedTravelMode,
                    speedMult: active.speedMultiplier
                )
                selectedMode = active.resolvedTravelMode
                speedMultiplier = SpeedModel.clampedMultiplier(active.speedMultiplier)
                routeReady = true
            }
        }
        scheduleManager.stopActiveDaemonRoute(stopSimulation: true)
        AlertKitAPI.present(
            title: String(localized: "Route Stopped"),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
    }

    private func prepareSaveRoute() {
        if !routeSimulator.currentRouteName.isEmpty {
            saveRouteName = routeSimulator.currentRouteName
        } else if !startPlace.name.isEmpty && !endPlace.name.isEmpty {
            saveRouteName = "\(startPlace.name) → \(endPlace.name)"
        } else {
            saveRouteName = String(localized: "Saved Route")
        }
        activeSheet = .saveRoute
    }

    private func commitSaveRoute() {
        let startLabel = startPlace.name.isEmpty ? String(localized: "Start") : startPlace.name
        let endLabel = endPlace.name.isEmpty ? String(localized: "Destination") : endPlace.name
        guard let saved = routeSimulator.makeSavedRoute(
            name: saveRouteName,
            startName: startLabel,
            endName: endLabel
        ) else {
            return
        }
        savedRouteManager.add(saved)
        activeSheet = nil
        AlertKitAPI.present(
            title: String(localized: "Route Saved!"),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
    }

    private func showRouteOnMap() {
        if let selectedPolyline = routeSimulator.routePolyline {
            let rect = selectedPolyline.boundingMapRect
            let padded = rect.insetBy(dx: -max(rect.size.width * 0.2, 2000), dy: -max(rect.size.height * 0.2, 2000))
            mapRegion = MKCoordinateRegion(padded)
        }
    }

    private func startRoute() {
        if ScheduledLocationManager.shared.daemonStatus?.activeRoute != nil {
            ScheduledLocationManager.shared.yieldActiveDaemonRoute()
        }
        routeSimulator.startSimulation(altitude: 0.0)

        AlertKitAPI.present(
            title: String(localized: "Route Started!"),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
    }
}
