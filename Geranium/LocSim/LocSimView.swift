//  Andromeda LocSim
//  Created by son3ra1n.
//  Enhanced version of Geranium.
//  Developed by son3ra1n.
//

import SwiftUI
import CoreLocation
import MapKit
import Combine
import AlertKit
import AndromedaCore

struct LocSimView: View {
    @StateObject private var appSettings = AppSettings()
    @StateObject private var routeSimulator = RouteSimulator()
    @ObservedObject private var simState = LocSimManager.shared
    @ObservedObject private var scheduleManager = ScheduledLocationManager.shared
    @Environment(\.scenePhase) private var scenePhase

    @State private var locationManager = CLLocationManager()
    @State private var lat: Double = 0.0
    @State private var long: Double = 0.0
    @State private var hasActiveLocation: Bool = false
    @State private var altitude: String = "0.0"
    @State private var tappedCoordinate: EquatableCoordinate? = nil
    @State private var bookmarkSheetToggle: Bool = false
    @State private var showRouteSheet: Bool = false
    @State private var showSearchBar: Bool = false
    @State private var searchText: String = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var isSearching: Bool = false
    @State private var mapRegion: MKCoordinateRegion? = nil
    @State private var lastRealMapCoordinate: CLLocationCoordinate2D? = nil
    @State private var latestMapUserCoordinate: CLLocationCoordinate2D? = nil

    private var hasUnstartedPlannedRoute: Bool {
        !routeSimulator.isSimulating && (routeSimulator.hasLoadedRoute || routeSimulator.routePolyline != nil || !routeSimulator.allRoutePolylines.isEmpty)
    }

    // Active scheduled route map overlay cache
    @State private var cachedScheduledRouteTaskID: String? = nil
    @State private var cachedScheduledRoutePolyline: MKPolyline? = nil
    @State private var scheduledPolylineVersion: Int = 0
    @State private var autoFramedScheduledTaskID: String? = nil

    // Joystick
    @State private var joystickActive: Bool = false
    @State private var joystickCoordinate: CLLocationCoordinate2D = CLLocationCoordinate2D(latitude: 0, longitude: 0)

    // Favorites
    @State private var showFavorites: Bool = false

    // App Profiles
    @State private var showAppProfiles: Bool = false

    // Timer
    @State private var showTimerPicker: Bool = false
    @State private var timerRemaining: Int = 0
    @State private var timerActive: Bool = false
    @State private var simTimer: Timer? = nil

    // Scheduled location
    @State private var showScheduledLocations: Bool = false
    @State private var daemonSyncTick: Int = 0
    private let daemonStateSyncTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var effectiveIsSimulating: Bool {
        simState.isSimulating || scheduleManager.isDaemonHoldingSimulation
    }

    private var isShowingActiveScheduledRoute: Bool {
        !routeSimulator.isSimulating
            && scheduleManager.daemonStatus?.activeRoute != nil
            && cachedScheduledRoutePolyline != nil
    }

    private var displayedRoutePolyline: MKPolyline? {
        if routeSimulator.isSimulating {
            return routeSimulator.routePolyline
        }
        if isShowingActiveScheduledRoute {
            return cachedScheduledRoutePolyline
        }
        return routeSimulator.routePolyline
    }

    private var displayedAllRoutePolylines: [MKPolyline] {
        if routeSimulator.isSimulating {
            return routeSimulator.allRoutePolylines
        }
        if isShowingActiveScheduledRoute {
            return cachedScheduledRoutePolyline.map { [$0] } ?? []
        }
        return routeSimulator.allRoutePolylines
    }

    private var displayedSelectedRouteIndex: Int {
        isShowingActiveScheduledRoute ? 0 : routeSimulator.selectedRouteIndex
    }

    private var displayedMovingPosition: CLLocationCoordinate2D? {
        if routeSimulator.isSimulating {
            return routeSimulator.currentPosition
        }
        if let active = scheduleManager.daemonStatus?.activeRoute,
           let lat = active.currentLatitude,
           let lon = active.currentLongitude {
            return CoordTransform.wgs84ToMap(CLLocationCoordinate2D(latitude: lat, longitude: lon), mode: .current)
        }
        return nil
    }

    private var displayedPolylineVersion: Int {
        (routeSimulator.polylineVersion * 10_000) + (scheduledPolylineVersion * 2) + (isShowingActiveScheduledRoute ? 1 : 0)
    }

    var body: some View {
        LocSimMainView()
    }

    @ViewBuilder
    private func LocSimMainView() -> some View {
        ZStack(alignment: .topTrailing) {
            // MARK: - Main Map
            CustomMapView(
                tappedCoordinate: $tappedCoordinate,
                moveToRegion: $mapRegion,
                routePolyline: displayedRoutePolyline,
                allRoutePolylines: displayedAllRoutePolylines,
                selectedRouteIndex: displayedSelectedRouteIndex,
                movingPosition: displayedMovingPosition,
                polylineVersion: displayedPolylineVersion,
                onUserLocationUpdate: { mapCoord in
                    latestMapUserCoordinate = mapCoord
                    if !LocSimManager.isSimulating && !scheduleManager.isDaemonHoldingSimulation {
                        lastRealMapCoordinate = mapCoord
                        persistRealMapCoordinate(mapCoord)
                    }
                }
            )
            .onAppear {
                loadPersistedRealMapCoordinate()
                locationManager.requestAlwaysAuthorization()
                scheduleManager.resyncOnLaunch {
                    handleScheduledCatchUpIfNeeded()
                    syncScheduledRouteOverlay()
                }
                syncScheduledRouteOverlay()
                scheduleManager.setRouteSimulationActive(routeSimulator.isSimulating && scenePhase == .active)
            }
            .onChange(of: tappedCoordinate) { newCoord in
                guard let coord = newCoord else { return }
                let altitudeValue = Double(altitude) ?? 0.0
                startSimulationFromMap(at: coord.coordinate, altitude: altitudeValue)
            }
            .ignoresSafeArea(.all, edges: [.top, .leading, .trailing])

            // MARK: - Address Search Overlay (Top)
            if showSearchBar {
                VStack(spacing: 0) {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(.gray)
                        TextField("Search address...", text: $searchText, onCommit: {
                            searchAddress()
                        })
                        .textFieldStyle(PlainTextFieldStyle())
                        .autocapitalization(.none)
                        .disableAutocorrection(true)

                        if isSearching {
                            ProgressView()
                                .scaleEffect(0.8)
                        }

                        if !searchText.isEmpty {
                            Button(action: {
                                searchText = ""
                                searchResults = []
                            }) {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.gray)
                            }
                        }

                        Button(action: {
                            withAnimation {
                                showSearchBar = false
                                searchText = ""
                                searchResults = []
                            }
                        }) {
                            Text("Cancel")
                                .font(.subheadline)
                        }
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color(UIColor.systemBackground))
                            .shadow(color: Color.black.opacity(0.2), radius: 8, x: 0, y: 4)
                    )
                    .padding(.horizontal, 12)
                    .padding(.top, 8)

                    if !searchResults.isEmpty {
                        ScrollView {
                            VStack(spacing: 0) {
                                ForEach(searchResults, id: \.self) { item in
                                    Button(action: {
                                        selectSearchResult(item)
                                    }) {
                                        HStack {
                                            Image(systemName: "mappin.circle.fill")
                                                .foregroundColor(.red)
                                                .font(.title3)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(item.name ?? String(localized: "Unknown"))
                                                    .font(.subheadline)
                                                    .fontWeight(.medium)
                                                    .foregroundColor(.primary)
                                                if let address = item.placemark.title {
                                                    Text(address)
                                                        .font(.caption)
                                                        .foregroundColor(.secondary)
                                                        .lineLimit(1)
                                                }
                                            }
                                            Spacer()
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                    }
                                    Divider()
                                        .padding(.leading, 44)
                                }
                            }
                        }
                        .frame(maxHeight: 250)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color(UIColor.systemBackground))
                                .shadow(color: Color.black.opacity(0.15), radius: 6, x: 0, y: 3)
                        )
                        .padding(.horizontal, 12)
                        .padding(.top, 4)
                    }
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(1)
            }

            // MARK: - Floating Quick Menu
            FloatingQuickMenu(
                onAction: { action in
                    handleQuickMenuAction(action)
                },
                joystickActive: joystickActive,
                timerActive: timerActive,
                isSimulating: effectiveIsSimulating
            )
            .padding(.trailing, 16)
            .padding(.top, 60)

            // MARK: - Joystick Overlay
            if joystickActive {
                JoystickView(
                    isActive: $joystickActive,
                    onMove: { newWgsCoord in
                        if scheduleManager.daemonStatus?.activeRoute != nil {
                            scheduleManager.yieldActiveDaemonRoute()
                        }
                        joystickCoordinate = newWgsCoord
                        hasActiveLocation = true
                        let location = CLLocation(
                            coordinate: newWgsCoord,
                            altitude: Double(altitude) ?? 0,
                            horizontalAccuracy: 5,
                            verticalAccuracy: 5,
                            timestamp: Date()
                        )
                        LocSimManager.startLocSim(location: location)
                        lat = newWgsCoord.latitude
                        long = newWgsCoord.longitude
                    },
                    currentCoordinate: $joystickCoordinate
                )
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }

            // MARK: - Bottom Map Controls (Route Controls, Timer, Real GPS)
            VStack {
                Spacer()
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 10) {
                        if routeSimulator.isSimulating {
                            HStack(spacing: 8) {
                                mapCapsuleButton(
                                    title: routeSimulator.isPaused ? "Resume" : "Pause",
                                    icon: routeSimulator.isPaused ? "play.fill" : "pause.fill",
                                    color: .orange
                                ) {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    routeSimulator.togglePause()
                                }

                                mapCapsuleButton(
                                    title: "Stop Route",
                                    icon: "stop.fill",
                                    color: .red,
                                    action: stopRouteFromMap
                                )

                                Text("\(Int(routeSimulator.progress * 100))%")
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundColor(.primary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 9)
                                    .background(.ultraThinMaterial)
                                    .clipShape(Capsule())
                                    .overlay(
                                        Capsule()
                                            .stroke(Color.white.opacity(0.25), lineWidth: 1)
                                    )
                                    .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 3)
                            }
                        } else if let activeScheduled = scheduleManager.daemonStatus?.activeRoute {
                            HStack(spacing: 8) {
                                mapCapsuleButton(
                                    title: activeScheduled.isPaused ? "Resume" : "Pause",
                                    icon: activeScheduled.isPaused ? "play.fill" : "pause.fill",
                                    color: .orange
                                ) {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    scheduleManager.toggleActiveDaemonRoutePause()
                                }

                                mapCapsuleButton(
                                    title: "Stop Route",
                                    icon: "stop.fill",
                                    color: .red
                                ) {
                                    stopScheduledRouteFromMap(activeScheduled)
                                }

                                Button(action: {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    showScheduledLocations = true
                                }) {
                                    HStack(spacing: 4) {
                                        Image(systemName: activeScheduled.isPaused ? "pause.circle.fill" : "calendar.badge.clock")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(activeScheduled.isPaused ? .orange : .teal)
                                        Text("\(Int((activeScheduled.progress * 100).rounded()))%")
                                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                                            .foregroundColor(.primary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 9)
                                    .background(.ultraThinMaterial)
                                    .clipShape(Capsule())
                                    .overlay(
                                        Capsule()
                                            .stroke(Color.white.opacity(0.25), lineWidth: 1)
                                    )
                                    .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 3)
                                }
                            }
                        } else if routeSimulator.hasLoadedRoute || hasUnstartedPlannedRoute {
                            HStack(spacing: 8) {
                                if routeSimulator.hasLoadedRoute {
                                    mapCapsuleButton(
                                        title: "Start Route",
                                        icon: "play.fill",
                                        color: .green,
                                        action: startRouteFromMap
                                    )
                                }

                                if hasUnstartedPlannedRoute {
                                    mapCapsuleButton(
                                        title: "Clear Route",
                                        icon: "xmark.circle.fill",
                                        color: .red,
                                        action: clearPlannedRoute
                                    )
                                }
                            }
                        }

                        if timerActive {
                            HStack(spacing: 8) {
                                Image(systemName: "timer")
                                    .foregroundColor(.orange)
                                Text(timerString())
                                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                                Button(action: { cancelTimer() }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.red.opacity(0.8))
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.ultraThinMaterial)
                            .cornerRadius(20)
                            .shadow(color: .black.opacity(0.15), radius: 8)
                        }
                    }

                    Spacer()

                    Button(action: centerMapOnCurrentLocation) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.blue)
                            .frame(width: 44, height: 44)
                            .background(.ultraThinMaterial)
                            .clipShape(Circle())
                            .overlay(
                                Circle()
                                    .stroke(Color.white.opacity(0.25), lineWidth: 1)
                            )
                            .shadow(color: .black.opacity(0.18), radius: 8, x: 0, y: 3)
                    }
                    .accessibilityLabel(Text("My Location"))
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .sheet(isPresented: $bookmarkSheetToggle) {
            BookMarkSlider(lat: $lat, long: $long)
        }
        .sheet(isPresented: $showRouteSheet) {
            RouteSimSheet(routeSimulator: routeSimulator, mapRegion: $mapRegion, isPresented: $showRouteSheet)
        }
        .sheet(isPresented: $showFavorites) {
            FavoritesView(
                isPresented: $showFavorites,
                currentLat: lat,
                currentLong: long,
                hasActiveLocation: hasActiveLocation,
                onSelectLocation: { favLat, favLong, name in
                    let wgsCoord = CLLocationCoordinate2D(latitude: favLat, longitude: favLong)
                    startSimulation(wgs84Coordinate: wgsCoord, altitude: Double(altitude) ?? 0.0, moveMap: true)
                    AlertKitAPI.present(title: "📍 \(name)", icon: .done, style: .iOS17AppleMusic, haptic: .success)
                },
                onSelectRoute: { savedRoute, autoStart in
                    routeSimulator.loadSavedRoute(savedRoute)
                    if let polyline = routeSimulator.routePolyline {
                        let rect = polyline.boundingMapRect
                        let padded = rect.insetBy(dx: -max(rect.size.width * 0.2, 2000), dy: -max(rect.size.height * 0.2, 2000))
                        mapRegion = MKCoordinateRegion(padded)
                    }
                    if autoStart {
                        if scheduleManager.daemonStatus?.activeRoute != nil {
                            scheduleManager.yieldActiveDaemonRoute()
                        }
                        routeSimulator.startSimulation(altitude: Double(altitude) ?? 0.0)
                        AlertKitAPI.present(
                            title: "🛣️ \(savedRoute.name)",
                            icon: .done,
                            style: .iOS17AppleMusic,
                            haptic: .success
                        )
                    } else {
                        showRouteSheet = true
                    }
                }
            )
        }
        .actionSheet(isPresented: $showTimerPicker) {
            ActionSheet(
                title: Text("Auto-Stop Timer"),
                message: Text("LocSim will stop automatically after:"),
                buttons: [
                    .default(Text("15 minutes")) { startTimer(minutes: 15) },
                    .default(Text("30 minutes")) { startTimer(minutes: 30) },
                    .default(Text("1 hour")) { startTimer(minutes: 60) },
                    .default(Text("2 hours")) { startTimer(minutes: 120) },
                    .cancel()
                ]
            )
        }
        .sheet(isPresented: $showAppProfiles) {
            AppProfilesView(isPresented: $showAppProfiles, currentLat: lat, currentLong: long, hasActiveLocation: hasActiveLocation) { profLat, profLong, name in
                let wgsCoord = CLLocationCoordinate2D(latitude: profLat, longitude: profLong)
                startSimulation(wgs84Coordinate: wgsCoord, altitude: Double(altitude) ?? 0.0, moveMap: true)
                AlertKitAPI.present(title: name, icon: .done, style: .iOS17AppleMusic, haptic: .success)
            }
        }
        .sheet(isPresented: $showScheduledLocations) {
            ScheduledLocationsView(
                isPresented: $showScheduledLocations,
                currentLat: lat,
                currentLong: long,
                hasActiveLocation: hasActiveLocation,
                currentAltitude: Double(altitude) ?? 0.0,
                onShowRouteOnMap: { task in
                    showScheduledTaskOnMap(task)
                },
                onFocusActiveRoute: {
                    focusActiveScheduledRouteOnMap()
                }
            )
        }
        .onChange(of: showScheduledLocations) { presented in
            if !presented {
                scheduleManager.loadDaemonState()
                syncScheduledRouteOverlay()
            }
        }
        .onChange(of: scheduleManager.daemonStatus?.activeRoute?.taskID) { _ in
            syncScheduledRouteOverlay()
        }
        .onReceive(daemonStateSyncTimer) { _ in
            guard scenePhase == .active else { return }
            daemonSyncTick += 1
            let hasActiveRoute = scheduleManager.daemonStatus?.activeRoute != nil
            if hasActiveRoute || daemonSyncTick % 3 == 0 {
                scheduleManager.loadDaemonState()
                syncScheduledRouteOverlay()
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                scheduleManager.resyncOnLaunch {
                    handleScheduledCatchUpIfNeeded()
                    syncScheduledRouteOverlay()
                }
                scheduleManager.setRouteSimulationActive(routeSimulator.isSimulating)
            } else {
                scheduleManager.setRouteSimulationActive(false)
            }
        }
        .onChange(of: routeSimulator.isSimulating) { running in
            scheduleManager.setRouteSimulationActive(running && scenePhase == .active)
        }
        .onDisappear {
            scheduleManager.setRouteSimulationActive(false)
        }
    }

    // MARK: - Simulation Entry Points

    /// Entry point for Apple MapKit coordinates (tap / MKLocalSearch), converting GCJ-02 -> WGS-84 in Mainland China.
    private func startSimulationFromMap(at mapCoordinate: CLLocationCoordinate2D, altitude: Double) {
        let wgsCoordinate = CoordTransform.mapToWgs84(mapCoordinate, mode: .current)
        startSimulation(wgs84Coordinate: wgsCoordinate, altitude: altitude, moveMap: false)
    }

    /// Entry point for coordinates already in WGS-84 (bookmarks, profiles, manual conversion).
    private func startSimulation(wgs84Coordinate: CLLocationCoordinate2D, altitude: Double, moveMap: Bool) {
        if scheduleManager.daemonStatus?.activeRoute != nil {
            scheduleManager.yieldActiveDaemonRoute()
        }
        self.lat = wgs84Coordinate.latitude
        self.long = wgs84Coordinate.longitude
        self.hasActiveLocation = true

        if moveMap {
            let displayCoord = CoordTransform.wgs84ToMap(wgs84Coordinate, mode: .current)
            self.mapRegion = MKCoordinateRegion(
                center: displayCoord,
                span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
            )
        }

        let location = CLLocation(
            coordinate: wgs84Coordinate,
            altitude: altitude,
            horizontalAccuracy: 5,
            verticalAccuracy: 5,
            timestamp: Date()
        )
        LocSimManager.startLocSim(location: location)

        joystickCoordinate = wgs84Coordinate

        AlertKitAPI.present(
            title: String(localized: "Started!"),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
    }

    // MARK: - Address Search
    private func searchAddress() {
        guard !searchText.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        isSearching = true
        searchResults = []

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = searchText

        let search = MKLocalSearch(request: request)
        search.start { response, _ in
            DispatchQueue.main.async {
                isSearching = false
                if let response = response {
                    searchResults = response.mapItems
                } else {
                    UIApplication.shared.alert(body: String(localized: "No results found for '\(searchText)'"))
                }
            }
        }
    }

    private func selectSearchResult(_ item: MKMapItem) {
        let mapCoordinate = item.placemark.coordinate
        let altitudeValue = Double(altitude) ?? 0.0

        let region = MKCoordinateRegion(
            center: mapCoordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
        )
        mapRegion = region

        startSimulationFromMap(at: mapCoordinate, altitude: altitudeValue)

        showSearchBar = false
        searchText = ""
        searchResults = []
    }

    // MARK: - Timer
    private func startTimer(minutes: Int) {
        timerRemaining = minutes * 60
        timerActive = true
        simTimer?.invalidate()
        simTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            if timerRemaining > 0 {
                timerRemaining -= 1
            } else {
                stopSimulation()
                cancelTimer()
            }
        }
        AlertKitAPI.present(
            title: String(localized: "Timer: \(minutes)m"),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
    }

    private func cancelTimer() {
        simTimer?.invalidate()
        simTimer = nil
        timerActive = false
        timerRemaining = 0
    }

    private func timerString() -> String {
        let h = timerRemaining / 3600
        let m = (timerRemaining % 3600) / 60
        let s = timerRemaining % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    // MARK: - Scheduled Location Catch-Up

    /// Applies a schedule that the daemon could not run (device rebooted,
    /// jailbreak inactive, daemon missing) within the 12h catch-up window.
    private func handleScheduledCatchUpIfNeeded() {
        guard let catchUp = scheduleManager.pendingCatchUp() else { return }
        let task = catchUp.task

        if task.action == .stopSimulation {
            if scheduleManager.daemonStatus?.activeRoute != nil {
                scheduleManager.stopActiveDaemonRoute(stopSimulation: false)
            }
            if routeSimulator.isSimulating {
                routeSimulator.stopSimulation()
            } else {
                LocSimManager.stopLocSim()
            }
            joystickActive = false
            hasActiveLocation = false
        } else if task.action == .simulateRoute {
            if Date().timeIntervalSince(catchUp.candidate) >= task.effectiveDurationSeconds {
                scheduleManager.markCaughtUp(task: task, at: catchUp.candidate)
                return
            }
            if scheduleManager.isDaemonReady {
                // The daemon resumes in-progress scheduled routes directly.
                return
            }
            scheduleManager.markCaughtUp(task: task, at: catchUp.candidate)
            return
        } else {
            let coordinate = CLLocationCoordinate2D(latitude: task.latitude, longitude: task.longitude)
            lat = coordinate.latitude
            long = coordinate.longitude
            hasActiveLocation = true
            joystickCoordinate = coordinate
            let location = CLLocation(
                coordinate: coordinate,
                altitude: task.altitude,
                horizontalAccuracy: 5,
                verticalAccuracy: 5,
                timestamp: Date()
            )
            LocSimManager.startLocSim(location: location)
        }

        scheduleManager.markCaughtUp(task: task, at: catchUp.candidate)
        AlertKitAPI.present(
            title: String(
                format: String(localized: "Missed schedule applied: %@"),
                task.name
            ),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
    }

    // MARK: - Quick Menu Handler
    private func handleQuickMenuAction(_ action: QuickMenuAction) {
        switch action {
        case .search:
            showSearchBar.toggle()
        case .favorites:
            showFavorites.toggle()
        case .appProfiles:
            showAppProfiles.toggle()
        case .joystick:
            if !joystickActive {
                if hasActiveLocation {
                    joystickCoordinate = CLLocationCoordinate2D(latitude: lat, longitude: long)
                } else if let current = locationManager.location?.coordinate {
                    // CLLocationManager reports WGS-84
                    joystickCoordinate = current
                    lat = current.latitude
                    long = current.longitude
                    hasActiveLocation = true
                } else {
                    UIApplication.shared.alert(
                        title: String(localized: "No Location Selected"),
                        body: String(localized: "Tap a spot on the map or pick a favorite first before starting the joystick.")
                    )
                    return
                }
            }
            withAnimation(.spring(response: 0.3)) {
                joystickActive.toggle()
            }
        case .route:
            showRouteSheet.toggle()
        case .altitude:
            UIApplication.shared.TextFieldAlert(
                title: String(localized: "Set Altitude"),
                message: String(localized: "Enter the altitude in meters."),
                textFieldPlaceHolder: String(localized: "Altitude (m)")
            ) { altitudeText, _ in
                if let altText = altitudeText, !altText.isEmpty {
                    self.altitude = altText
                    AlertKitAPI.present(
                        title: String(localized: "Altitude Set!"),
                        icon: .done,
                        style: .iOS17AppleMusic,
                        haptic: .success
                    )
                }
            }
        case .timer:
            showTimerPicker = true
        case .schedule:
            showScheduledLocations = true
        case .stop:
            if effectiveIsSimulating {
                stopSimulation()
            } else {
                resumeOrStartSimulation()
            }
        }
    }

    private func resumeOrStartSimulation() {
        guard let lastLoc = simState.lastSimulatedLocation else {
            UIApplication.shared.alert(
                title: String(localized: "No Location Selected"),
                body: String(localized: "Tap a spot on the map or pick a location first before starting simulation.")
            )
            return
        }
        let altitudeValue = Double(altitude) ?? lastLoc.altitude
        startSimulation(wgs84Coordinate: lastLoc.coordinate, altitude: altitudeValue, moveMap: false)
    }

    private func stopSimulation() {
        let daemonWasActive = scheduleManager.daemonStatus?.activeRoute != nil || scheduleManager.isDaemonHoldingSimulation
        scheduleManager.recordLocalStop(sendDaemonSignal: daemonWasActive)
        if routeSimulator.isSimulating {
            routeSimulator.stopSimulation()
        } else {
            LocSimManager.stopLocSim()
        }
        joystickActive = false
        hasActiveLocation = false
        cancelTimer()
        syncScheduledRouteOverlay()
        AlertKitAPI.present(
            title: String(localized: "Stopped!"),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
    }

    @ViewBuilder
    private func mapCapsuleButton(
        title: LocalizedStringKey,
        icon: String,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundColor(color)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(color.opacity(0.35), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 3)
        }
    }

    private func startRouteFromMap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if scheduleManager.daemonStatus?.activeRoute != nil {
            scheduleManager.yieldActiveDaemonRoute()
        }
        routeSimulator.startSimulation(altitude: Double(altitude) ?? 0.0)
        AlertKitAPI.present(
            title: String(localized: "Route Started"),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
    }

    private func stopRouteFromMap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let daemonWasActive = scheduleManager.daemonStatus?.activeRoute != nil || scheduleManager.isDaemonHoldingSimulation
        if daemonWasActive {
            scheduleManager.recordLocalStop(sendDaemonSignal: true)
        }
        routeSimulator.stopSimulation()
        joystickActive = false
        hasActiveLocation = false
        syncScheduledRouteOverlay()
        AlertKitAPI.present(
            title: String(localized: "Route Stopped"),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
    }

    private func stopScheduledRouteFromMap(_ active: ScheduledLocationManager.ActiveDaemonRoute) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if let uuid = UUID(uuidString: active.taskID) {
            let coords = scheduleManager.loadRouteCoordinates(for: uuid)
            if coords.count >= 2 {
                let matchedTask = scheduleManager.tasks.first(where: { $0.id == uuid })
                let displayName = active.taskName.isEmpty
                    ? (matchedTask?.name ?? String(localized: "Scheduled Route"))
                    : active.taskName
                routeSimulator.loadScheduledRoute(
                    wgsCoords: coords,
                    name: displayName,
                    mode: active.resolvedTravelMode,
                    speedMult: active.speedMultiplier
                )
            }
        }
        scheduleManager.stopActiveDaemonRoute(stopSimulation: true)
        joystickActive = false
        hasActiveLocation = false
        cancelTimer()
        syncScheduledRouteOverlay()
        AlertKitAPI.present(
            title: String(localized: "Route Stopped"),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
    }

    private func showScheduledTaskOnMap(_ task: ScheduledLocation) {
        let coords = scheduleManager.loadRouteCoordinates(for: task.id)
        guard coords.count >= 2 else { return }
        routeSimulator.loadScheduledRoute(
            wgsCoords: coords,
            name: task.name,
            mode: task.resolvedTravelMode,
            speedMult: task.resolvedSpeedMultiplier
        )
        showScheduledLocations = false
        if let polyline = routeSimulator.routePolyline {
            frameMapToPolyline(polyline)
        }
    }

    private func focusActiveScheduledRouteOnMap() {
        showScheduledLocations = false
        syncScheduledRouteOverlay()
        if let polyline = cachedScheduledRoutePolyline {
            frameMapToPolyline(polyline)
        } else if let moving = displayedMovingPosition {
            mapRegion = MKCoordinateRegion(
                center: moving,
                span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
            )
        }
    }

    private func frameMapToPolyline(_ polyline: MKPolyline) {
        let rect = polyline.boundingMapRect
        let padded = rect.insetBy(
            dx: -max(rect.size.width * 0.2, 2000),
            dy: -max(rect.size.height * 0.2, 2000)
        )
        mapRegion = MKCoordinateRegion(padded)
    }

    private func syncScheduledRouteOverlay() {
        guard let active = scheduleManager.daemonStatus?.activeRoute else {
            if cachedScheduledRouteTaskID != nil || cachedScheduledRoutePolyline != nil {
                cachedScheduledRouteTaskID = nil
                cachedScheduledRoutePolyline = nil
                autoFramedScheduledTaskID = nil
                scheduledPolylineVersion += 1
            }
            return
        }

        if cachedScheduledRouteTaskID == active.taskID, cachedScheduledRoutePolyline != nil {
            return
        }

        guard let uuid = UUID(uuidString: active.taskID) else { return }
        let wgsCoords = scheduleManager.loadRouteCoordinates(for: uuid)
        guard wgsCoords.count >= 2 else { return }

        var mapCoords = wgsCoords.map { CoordTransform.wgs84ToMap($0, mode: .current) }
        let polyline = MKPolyline(coordinates: &mapCoords, count: mapCoords.count)
        cachedScheduledRouteTaskID = active.taskID
        cachedScheduledRoutePolyline = polyline
        scheduledPolylineVersion += 1

        if autoFramedScheduledTaskID != active.taskID && !routeSimulator.isSimulating {
            autoFramedScheduledTaskID = active.taskID
            frameMapToPolyline(polyline)
        }
    }

    private func clearPlannedRoute() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        routeSimulator.clearRoute()
        AlertKitAPI.present(
            title: String(localized: "Route Cleared"),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
    }

    private func centerMapOnCurrentLocation() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let span = MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)

        // 1. Active route or scheduled route -> follow current moving position.
        if let moving = displayedMovingPosition,
           CLLocationCoordinate2DIsValid(moving),
           (moving.latitude != 0 || moving.longitude != 0) {
            mapRegion = MKCoordinateRegion(center: moving, span: span)
            return
        }

        // 2. Single-point simulation or daemon holding a simulated location -> center on active simulated dot.
        if effectiveIsSimulating {
            if let dot = latestMapUserCoordinate {
                mapRegion = MKCoordinateRegion(center: dot, span: span)
                return
            }
            if let lastSim = simState.lastSimulatedLocation?.coordinate,
               CLLocationCoordinate2DIsValid(lastSim),
               (lastSim.latitude != 0 || lastSim.longitude != 0) {
                mapRegion = MKCoordinateRegion(center: CoordTransform.wgs84ToMap(lastSim, mode: .current), span: span)
                return
            }
            if let daemonCoord = scheduleManager.lastDaemonSimulatedCoordinate,
               CLLocationCoordinate2DIsValid(daemonCoord),
               (daemonCoord.latitude != 0 || daemonCoord.longitude != 0) {
                mapRegion = MKCoordinateRegion(center: CoordTransform.wgs84ToMap(daemonCoord, mode: .current), span: span)
                return
            }
            if let cachedReal = lastRealMapCoordinate {
                mapRegion = MKCoordinateRegion(center: cachedReal, span: span)
                return
            }
        }

        // 3. Not simulating -> center on real GPS.
        if let dot = latestMapUserCoordinate {
            mapRegion = MKCoordinateRegion(center: dot, span: span)
            return
        }
        if let cachedReal = lastRealMapCoordinate {
            mapRegion = MKCoordinateRegion(center: cachedReal, span: span)
            return
        }
        if let wgs = locationManager.location?.coordinate,
           CLLocationCoordinate2DIsValid(wgs),
           (wgs.latitude != 0 || wgs.longitude != 0) {
            let mapCoord = CoordTransform.wgs84ToMap(wgs, mode: .current)
            lastRealMapCoordinate = mapCoord
            persistRealMapCoordinate(mapCoord)
            mapRegion = MKCoordinateRegion(center: mapCoord, span: span)
            return
        }

        locationManager.requestWhenInUseAuthorization()
        UIApplication.shared.alert(
            title: String(localized: "Notice"),
            body: String(localized: "Unable to get current GPS location. Please check Location Services permission.")
        )
    }

    private func persistRealMapCoordinate(_ coord: CLLocationCoordinate2D) {
        let defaults = UserDefaults(suiteName: sharedUserDefaultsSuiteName)
        defaults?.set(coord.latitude, forKey: "locsim_last_real_map_lat")
        defaults?.set(coord.longitude, forKey: "locsim_last_real_map_lon")
    }

    private func loadPersistedRealMapCoordinate() {
        guard lastRealMapCoordinate == nil else { return }
        let defaults = UserDefaults(suiteName: sharedUserDefaultsSuiteName)
        guard let savedLat = defaults?.object(forKey: "locsim_last_real_map_lat") as? Double,
              let savedLon = defaults?.object(forKey: "locsim_last_real_map_lon") as? Double,
              (savedLat != 0 || savedLon != 0) else {
            return
        }
        let coord = CLLocationCoordinate2D(latitude: savedLat, longitude: savedLon)
        if CLLocationCoordinate2DIsValid(coord) {
            lastRealMapCoordinate = coord
        }
    }

    // MARK: - Modern UI Helpers
    private func controlIcon(systemName: String, color: Color = .indigo) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 18, weight: .bold))
            .foregroundColor(.white)
            .frame(width: 44, height: 44)
            .background(color.opacity(0.9))
            .background(.ultraThinMaterial)
            .clipShape(Circle())
            .shadow(color: color.opacity(0.3), radius: 8, x: 0, y: 4)
            .overlay(
                Circle()
                    .stroke(Color.white.opacity(0.2), lineWidth: 1)
            )
    }
}

#Preview {
    LocSimView()
}
