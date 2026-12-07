//  Andromeda LocSim
//  Created by son3ra1n.
//  Enhanced version of Geranium.
//  Developed by son3ra1n.
//

import SwiftUI
import CoreLocation
import MapKit
import AlertKit

struct LocSimView: View {
    @StateObject private var appSettings = AppSettings()
    @StateObject private var routeSimulator = RouteSimulator()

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
                routePolyline: routeSimulator.routePolyline,
                allRoutePolylines: routeSimulator.allRoutePolylines,
                selectedRouteIndex: routeSimulator.selectedRouteIndex,
                movingPosition: routeSimulator.currentPosition,
                polylineVersion: routeSimulator.polylineVersion
            )
            .onAppear {
                CLLocationManager().requestAlwaysAuthorization()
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
                timerActive: timerActive
            )
            .padding(.trailing, 16)
            .padding(.top, 60)

            // MARK: - Joystick Overlay
            if joystickActive {
                JoystickView(
                    isActive: $joystickActive,
                    onMove: { newWgsCoord in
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

            // MARK: - Timer Countdown
            if timerActive {
                VStack {
                    Spacer()
                    HStack {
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
                        Spacer()
                    }
                    .padding(.leading, 16)
                    .padding(.bottom, 20)
                }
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
    }

    // MARK: - Simulation Entry Points

    /// Entry point for Apple MapKit coordinates (tap / MKLocalSearch), converting GCJ-02 -> WGS-84 in Mainland China.
    private func startSimulationFromMap(at mapCoordinate: CLLocationCoordinate2D, altitude: Double) {
        let wgsCoordinate = CoordTransform.mapToWgs84(mapCoordinate)
        startSimulation(wgs84Coordinate: wgsCoordinate, altitude: altitude, moveMap: false)
    }

    /// Entry point for coordinates already in WGS-84 (bookmarks, profiles, manual conversion).
    private func startSimulation(wgs84Coordinate: CLLocationCoordinate2D, altitude: Double, moveMap: Bool) {
        self.lat = wgs84Coordinate.latitude
        self.long = wgs84Coordinate.longitude
        self.hasActiveLocation = true

        if moveMap {
            let displayCoord = CoordTransform.wgs84ToMap(wgs84Coordinate)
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
        case .stop:
            stopSimulation()
        }
    }

    private func stopSimulation() {
        LocSimManager.stopLocSim()
        joystickActive = false
        hasActiveLocation = false
        cancelTimer()
        AlertKitAPI.present(
            title: String(localized: "Stopped!"),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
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
