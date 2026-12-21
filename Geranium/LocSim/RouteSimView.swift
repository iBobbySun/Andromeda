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

    @State private var startText: String = ""
    @State private var endText: String = ""
    @State private var startCoord: CLLocationCoordinate2D? = nil
    @State private var endCoord: CLLocationCoordinate2D? = nil
    @State private var selectedMode: TravelMode = .driving
    @State private var isSearchingStart: Bool = false
    @State private var isSearchingEnd: Bool = false
    @State private var startResults: [MKMapItem] = []
    @State private var endResults: [MKMapItem] = []
    @State private var activeField: ActiveField = .none
    @State private var routeReady: Bool = false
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

    enum ActiveField {
        case none, start, end
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    if routeSimulator.isSimulating {
                        simulationStatusCard
                    } else {
                        if let activeScheduled = scheduleManager.daemonStatus?.activeRoute {
                            scheduledRouteStatusCard(activeScheduled)
                        }

                        // MARK: - Start Point
                        locationCard(
                            title: String(localized: "Start Point"),
                            icon: "play.circle.fill",
                            iconColor: .green,
                            text: $startText,
                            isSearching: isSearchingStart,
                            results: startResults,
                            selectedCoord: startCoord,
                            field: .start
                        )

                        Image(systemName: "arrow.down.circle.fill")
                            .font(.title2)
                            .foregroundColor(.accentColor)

                        // MARK: - End Point
                        locationCard(
                            title: String(localized: "Destination"),
                            icon: "flag.checkered.circle.fill",
                            iconColor: .red,
                            text: $endText,
                            isSearching: isSearchingEnd,
                            results: endResults,
                            selectedCoord: endCoord,
                            field: .end
                        )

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
                                    .fill((startCoord != nil && endCoord != nil) ?
                                          Color.indigo : Color.gray)
                            )
                            .foregroundColor(.white)
                            .font(.headline)
                        }
                        .disabled(startCoord == nil || endCoord == nil || routeSimulator.isCalculatingRoute)
                        .padding(.horizontal)

                        // MARK: - Route Ready (Apple Maps or GPX / Saved)
                        if (routeReady || routeSimulator.hasLoadedRoute) && routeSimulator.hasLoadedRoute {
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
                                        routeOptionCard(option: option, index: idx)
                                    }
                                } else {
                                    loadedRouteSummaryCard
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
                    speedMultiplier = min(max(routeSimulator.speedMultiplier, 0.1), 10.0)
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
                    saveRouteSheet
                case .savedRoutes:
                    SavedRoutesPickerSheet(
                        onPickRoute: { saved in
                            routeSimulator.loadSavedRoute(saved)
                            selectedMode = saved.resolvedTravelMode
                            speedMultiplier = min(max(saved.speedMultiplier, 0.1), 10.0)
                            startText = saved.startName
                            endText = saved.endName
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

    // MARK: - Loaded GPX / Saved Route Summary
    private var loadedRouteSummaryCard: some View {
        HStack(spacing: 12) {
            Image(systemName: routeSimulator.currentRouteSource == .gpx ? "doc.richtext.fill" : "star.fill")
                .font(.title2)
                .foregroundColor(routeSimulator.currentRouteSource == .gpx ? .indigo : .orange)
                .frame(width: 40, height: 40)
                .background(Color.indigo.opacity(0.12))
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text(routeSimulator.currentRouteName.isEmpty ? String(localized: "Loaded Route") : routeSimulator.currentRouteName)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                HStack(spacing: 12) {
                    Text(formattedDistance(routeSimulator.currentRouteDistance))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("\(routeSimulator.totalPoints) \(String(localized: "pts"))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("\(String(localized: "ETA:")) \(routeSimulator.estimatedTime)")
                        .font(.caption)
                        .foregroundColor(.accentColor)
                }
            }
            Spacer()
        }
        .padding(12)
        .background(.ultraThinMaterial)
        .cornerRadius(14)
        .padding(.horizontal)
    }

    // MARK: - Route Option Card
    private func routeOptionCard(option: RouteOption, index: Int) -> some View {
        let isSelected = routeSimulator.selectedRouteIndex == index
        let routeColors: [Color] = [.blue, .orange, .purple, .pink]
        let color = routeColors[index % routeColors.count]

        return Button(action: {
            routeSimulator.selectRoute(at: index)
            showRouteOnMap()
        }) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(color)
                    .frame(width: 6, height: 50)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(option.name)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        if index == 0 {
                            Text("FASTEST")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.2))
                                .foregroundColor(.green)
                                .cornerRadius(4)
                        }
                    }

                    HStack(spacing: 16) {
                        HStack(spacing: 4) {
                            Image(systemName: "ruler")
                                .font(.caption2)
                            Text(option.distanceText)
                                .font(.caption)
                        }
                        .foregroundColor(.secondary)

                        HStack(spacing: 4) {
                            Image(systemName: "clock")
                                .font(.caption2)
                            Text(option.etaText)
                                .font(.caption)
                        }
                        .foregroundColor(.secondary)

                        HStack(spacing: 4) {
                            Image(systemName: "point.3.connected.trianglepath.dotted")
                                .font(.caption2)
                            Text("\(option.route.polyline.pointCount) \(String(localized: "pts"))")
                                .font(.caption)
                        }
                        .foregroundColor(.secondary)
                    }

                    if speedMultiplier != 1.0 {
                        HStack(spacing: 4) {
                            Image(systemName: "speedometer")
                                .font(.caption2)
                            Text("\(String(format: "%.1f", speedMultiplier))x: \(routeSimulator.estimatedTime)")
                                .font(.caption)
                                .foregroundColor(.accentColor)
                        }
                    }
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.accentColor)
                        .font(.title3)
                }
            }
            .padding(12)
            .background(.ultraThinMaterial)
            .cornerRadius(14)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isSelected ? color : Color.white.opacity(0.2), lineWidth: 2)
            )
        }
        .foregroundColor(.primary)
        .padding(.horizontal)
    }

    // MARK: - Active Scheduled Route Card
    private func scheduledRouteStatusCard(_ active: ScheduledLocationManager.ActiveDaemonRoute) -> some View {
        VStack(spacing: 12) {
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: active.isPaused ? "pause.circle.fill" : "calendar.badge.clock")
                        .foregroundColor(active.isPaused ? .orange : .teal)
                    Text(active.taskName.isEmpty ? String(localized: "Scheduled Route") : active.taskName)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Text("\(Int((active.progress * 100).rounded()))%")
                        .font(.title3)
                        .fontWeight(.bold)
                        .foregroundColor(active.isPaused ? .orange : .teal)
                }

                if !active.startName.isEmpty || !active.endName.isEmpty {
                    HStack {
                        Text("\(active.startName) → \(active.endName)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                        Spacer()
                    }
                }

                ProgressView(value: active.progress)
                    .progressViewStyle(LinearProgressViewStyle(tint: active.isPaused ? .orange : .teal))

                HStack {
                    Text(active.isPaused
                         ? String(localized: "Paused")
                         : String(format: String(localized: "Scheduled Route · %.1fx"), active.speedMultiplier))
                        .font(.caption)
                        .foregroundColor(active.isPaused ? .orange : .secondary)
                    Spacer()
                    if !active.isPaused {
                        let eta = scheduleManager.projectedEndDate(for: active, atSpeedMultiplier: active.speedMultiplier)
                        Text(String(format: String(localized: "ETA: %@"), ScheduledLocation.timeFormatter.string(from: eta)))
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }
            }

            HStack(spacing: 12) {
                Button(action: {
                    scheduleManager.toggleActiveDaemonRoutePause()
                }) {
                    HStack {
                        Image(systemName: active.isPaused ? "play.fill" : "pause.fill")
                        Text(active.isPaused ? String(localized: "Resume") : String(localized: "Pause"))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.orange)
                    )
                    .foregroundColor(.white)
                    .font(.subheadline.weight(.semibold))
                }

                Button(action: {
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
                            speedMultiplier = min(max(active.speedMultiplier, 0.1), 10.0)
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
                }) {
                    HStack {
                        Image(systemName: "stop.fill")
                        Text("Stop")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.red)
                    )
                    .foregroundColor(.white)
                    .font(.subheadline.weight(.semibold))
                }
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(UIColor.secondarySystemBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke((active.isPaused ? Color.orange : Color.teal).opacity(0.35), lineWidth: 1.5)
        )
        .padding(.horizontal)
    }

    // MARK: - Simulation Status Card
    private var simulationStatusCard: some View {
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: selectedMode.icon)
                        .foregroundColor(.accentColor)
                    Text("Route in Progress")
                        .font(.headline)
                    Spacer()
                    Text("\(Int(routeSimulator.progress * 100))%")
                        .font(.title3)
                        .fontWeight(.bold)
                        .foregroundColor(.accentColor)
                }

                ProgressView(value: routeSimulator.progress)
                    .progressViewStyle(LinearProgressViewStyle(tint: .accentColor))

                HStack {
                    Text("\(String(localized: "Point")) \(routeSimulator.currentPointIndex)/\(routeSimulator.totalPoints)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("\(String(localized: "ETA:")) \(routeSimulator.estimatedTime)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(UIColor.secondarySystemBackground))
            )

            HStack(spacing: 12) {
                Button(action: {
                    routeSimulator.togglePause()
                }) {
                    HStack {
                        Image(systemName: routeSimulator.isPaused ? "play.fill" : "pause.fill")
                        Text(routeSimulator.isPaused ? String(localized: "Resume") : String(localized: "Pause"))
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color.orange)
                    )
                    .foregroundColor(.white)
                    .font(.headline)
                }

                Button(action: {
                    routeSimulator.stopSimulation()
                    routeReady = routeSimulator.hasLoadedRoute
                    AlertKitAPI.present(
                        title: String(localized: "Route Stopped"),
                        icon: .done,
                        style: .iOS17AppleMusic,
                        haptic: .success
                    )
                }) {
                    HStack {
                        Image(systemName: "stop.fill")
                        Text("Stop")
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color.red)
                    )
                    .foregroundColor(.white)
                    .font(.headline)
                }
            }

            Button(action: prepareSaveRoute) {
                HStack {
                    Image(systemName: "star.fill")
                    Text("Save Current Route to Favorites")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.indigo.opacity(0.15))
                )
                .foregroundColor(.indigo)
                .font(.subheadline.weight(.semibold))
            }

            if let pos = routeSimulator.currentPosition {
                HStack {
                    Image(systemName: "location.fill")
                        .foregroundColor(.blue)
                    Text(String(format: "%.5f, %.5f", pos.latitude, pos.longitude))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.horizontal)
    }

    // MARK: - Save Route Sheet
    private var saveRouteSheet: some View {
        NavigationView {
            Form {
                Section(header: Text("Route Name")) {
                    TextField("e.g. Home to Office", text: $saveRouteName)
                }
                Section(header: Text("Route Info")) {
                    HStack {
                        Text("Distance")
                        Spacer()
                        Text(formattedDistance(routeSimulator.currentRouteDistance))
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Travel Mode")
                        Spacer()
                        Text(routeSimulator.travelMode.localizedName)
                            .foregroundColor(.secondary)
                    }
                }
                Section {
                    Button(action: commitSaveRoute) {
                        HStack {
                            Image(systemName: "star.fill")
                            Text("Save Route")
                        }
                        .foregroundColor(.indigo)
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
            }
            .navigationTitle("Save Route")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { activeSheet = nil }
                }
            }
        }
    }

    // MARK: - Location Card
    @ViewBuilder
    private func locationCard(
        title: String,
        icon: String,
        iconColor: Color,
        text: Binding<String>,
        isSearching: Bool,
        results: [MKMapItem],
        selectedCoord: CLLocationCoordinate2D?,
        field: ActiveField
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(iconColor)
                    .font(.title3)
                Text(title)
                    .font(.headline)
                if selectedCoord != nil {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                }
                Spacer()
                Button(action: {
                    activeSheet = .favoriteLocation(field == .start ? .start : .end)
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                        Text("Favorites")
                            .font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(Color.orange.opacity(0.15))
                    )
                    .foregroundColor(.orange)
                }
            }
            .padding(.horizontal)

            HStack {
                TextField("Search address...", text: text, onCommit: {
                    searchLocation(query: text.wrappedValue, field: field)
                })
                .textFieldStyle(RoundedBorderTextFieldStyle())
                .onTapGesture {
                    activeField = field
                }

                if isSearching {
                    ProgressView()
                        .scaleEffect(0.7)
                }

                Button(action: {
                    searchLocation(query: text.wrappedValue, field: field)
                }) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.accentColor)
                }
            }
            .padding(.horizontal)

            if selectedCoord != nil {
                HStack {
                    Image(systemName: "mappin")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Text(String(format: "%.4f, %.4f", selectedCoord!.latitude, selectedCoord!.longitude))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal)
            }

            if activeField == field && !results.isEmpty {
                VStack(spacing: 0) {
                    ForEach(results.prefix(5), id: \.self) { item in
                        Button(action: {
                            selectLocation(item, field: field)
                        }) {
                            HStack {
                                Image(systemName: "mappin.circle.fill")
                                    .foregroundColor(iconColor)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.name ?? String(localized: "Unknown"))
                                        .font(.subheadline)
                                        .foregroundColor(.primary)
                                    if let addr = item.placemark.title {
                                        Text(addr)
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.horizontal)
                            .padding(.vertical, 6)
                        }
                        Divider().padding(.leading, 40)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(UIColor.tertiarySystemBackground))
                )
                .padding(.horizontal)
            }
        }
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .cornerRadius(16)
        .padding(.horizontal)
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
    private func searchLocation(query: String, field: ActiveField) {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return }

        activeField = field

        if field == .start { isSearchingStart = true }
        else { isSearchingEnd = true }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query

        let search = MKLocalSearch(request: request)
        search.start { response, _ in
            DispatchQueue.main.async {
                if field == .start { isSearchingStart = false }
                else { isSearchingEnd = false }

                if let items = response?.mapItems {
                    if field == .start { startResults = items }
                    else { endResults = items }
                }
            }
        }
    }

    private func selectLocation(_ item: MKMapItem, field: ActiveField) {
        let coord = item.placemark.coordinate

        if field == .start {
            startCoord = coord
            startText = item.name ?? String(localized: "Selected")
            startResults = []
        } else {
            endCoord = coord
            endText = item.name ?? String(localized: "Selected")
            endResults = []
        }

        activeField = .none
        routeReady = false
    }

    private func selectFavoriteLocation(_ item: SavedLocationItem, target: FavoritePickerTarget) {
        let mapCoord = CoordTransform.wgs84ToMap(CLLocationCoordinate2D(latitude: item.lat, longitude: item.long), mode: .current)

        if target == .start {
            startCoord = mapCoord
            startText = item.name
            startResults = []
        } else {
            endCoord = mapCoord
            endText = item.name
            endResults = []
        }

        activeField = .none
        routeReady = false
    }

    private func calculateRoute() {
        guard let start = startCoord, let end = endCoord else { return }
        let defaultName = "\(startText) → \(endText)"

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
        startCoord = routeSimulator.routePolyline?.coordinate
        endCoord = pendingGPXCoords.last
        startText = pendingGPXName
        endText = "\(pendingGPXCoords.count) \(String(localized: "pts"))"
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

    private func prepareSaveRoute() {
        if !routeSimulator.currentRouteName.isEmpty {
            saveRouteName = routeSimulator.currentRouteName
        } else if !startText.isEmpty && !endText.isEmpty {
            saveRouteName = "\(startText) → \(endText)"
        } else {
            saveRouteName = String(localized: "Saved Route")
        }
        activeSheet = .saveRoute
    }

    private func commitSaveRoute() {
        let startLabel = startText.isEmpty ? String(localized: "Start") : startText
        let endLabel = endText.isEmpty ? String(localized: "Destination") : endText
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

enum FavoritePickerTarget: Int, Identifiable {
    case start
    case end

    var id: Int { rawValue }
}

struct SavedLocationItem: Identifiable {
    let id: Int
    let name: String
    let lat: Double
    let long: Double
}

struct FavoriteLocationPickerSheet: View {
    let title: String
    let accentColor: Color
    let onSelect: (SavedLocationItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var items: [SavedLocationItem] = []
    @State private var searchText: String = ""

    private var filteredItems: [SavedLocationItem] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return items }
        return items.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
    }

    var body: some View {
        NavigationView {
            Group {
                if items.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "star.slash")
                            .font(.system(size: 46))
                            .foregroundColor(.secondary.opacity(0.5))
                        Text("No Saved Locations")
                            .font(.headline)
                            .foregroundColor(.secondary)
                        Text("Save locations in Favorites first, then pick them here.")
                            .font(.caption)
                            .foregroundColor(.secondary.opacity(0.8))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }
                } else if filteredItems.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 40))
                            .foregroundColor(.secondary.opacity(0.5))
                        Text("No matching locations")
                            .font(.headline)
                            .foregroundColor(.secondary)
                    }
                } else {
                    List(filteredItems) { item in
                        Button(action: {
                            onSelect(item)
                            dismiss()
                        }) {
                            HStack(spacing: 12) {
                                Image(systemName: iconName(for: item.name))
                                    .foregroundColor(accentColor)
                                    .frame(width: 34, height: 34)
                                    .background(accentColor.opacity(0.12))
                                    .clipShape(Circle())

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                    Text(String(format: "%.5f, %.5f", item.lat, item.long))
                                        .font(.caption.monospaced())
                                        .foregroundColor(.secondary)
                                }

                                Spacer()

                                Image(systemName: "arrow.down.circle.fill")
                                    .foregroundColor(accentColor)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .searchable(text: $searchText, prompt: Text("Search saved locations..."))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear {
                items = BookMarkRetrieve().enumerated().compactMap { index, bookmark in
                    guard let lat = bookmark["lat"] as? Double,
                          let long = bookmark["long"] as? Double else {
                        return nil
                    }
                    let name = bookmark["name"] as? String ?? String(localized: "Unknown")
                    return SavedLocationItem(id: index, name: name, lat: lat, long: long)
                }
            }
        }
    }

    private func iconName(for name: String) -> String {
        switch name {
        case "Home": return "house.fill"
        case "Work": return "briefcase.fill"
        case "Gym": return "figure.run"
        case "School": return "graduationcap.fill"
        default: return "mappin.circle.fill"
        }
    }
}

private struct SavedRoutesPickerSheet: View {
    let onPickRoute: (SavedRoute) -> Void
    let onClose: () -> Void

    @ObservedObject private var savedRouteManager = SavedRouteManager.shared
    @ObservedObject private var scheduleManager = ScheduledLocationManager.shared
    @State private var listEditMode: EditMode = .inactive
    @State private var routeBeingEdited: SavedRoute? = nil

    private var isReordering: Bool {
        listEditMode == .active
    }

    var body: some View {
        NavigationView {
            SavedRoutesListView(
                savedRouteManager: savedRouteManager,
                editMode: $listEditMode,
                mode: .picker(onPickRoute: onPickRoute),
                onEditRoute: { route in
                    routeBeingEdited = route
                }
            )
            .navigationTitle("Saved Routes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") { onClose() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if savedRouteManager.routes.count >= 2 {
                        Button(action: {
                            withAnimation {
                                listEditMode = isReordering ? .inactive : .active
                            }
                        }) {
                            Text(isReordering ? "Done" : "Sort")
                                .fontWeight(isReordering ? .semibold : .regular)
                        }
                    }
                }
            }
            .sheet(item: $routeBeingEdited) { route in
                EditRouteSheet(route: route) { updatedRoute in
                    savedRouteManager.update(updatedRoute)
                }
            }
        }
    }
}
