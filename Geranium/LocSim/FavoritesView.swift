//
//  FavoritesView.swift
//  Andromeda
//
//  Developed by son3ra1n.
//

import SwiftUI
import MapKit
import AlertKit
import AndromedaCore

struct FavoritesView: View {
    @Binding var isPresented: Bool
    var currentLat: Double
    var currentLong: Double
    var hasActiveLocation: Bool = false
    var onSelectLocation: (Double, Double, String) -> Void
    var onSelectRoute: (SavedRoute, Bool) -> Void = { _, _ in }

    @ObservedObject private var savedRouteManager = SavedRouteManager.shared

    @State private var selectedTab: FavoriteTab = .locations
    @State private var bookmarks: [[String: Any]] = []
    @State private var showAddSheet = false
    @State private var newName = ""

    // Add Favorite search state
    @State private var addInputMode: AddLocationMode = .search
    @State private var addSearchText = ""
    @State private var addSearchResults: [MKMapItem] = []
    @State private var isAddSearching = false
    @State private var selectedSearchMapCoord: CLLocationCoordinate2D? = nil
    @State private var selectedSearchWgs84: CLLocationCoordinate2D? = nil
    @State private var selectedSearchPlaceName = ""
    @State private var selectedSearchPlaceAddress = ""

    // Manual coordinate entry state
    @State private var pasteCoordinateText = ""
    @State private var manualLat = ""
    @State private var manualLon = ""
    @State private var manualCRS: CoordinateSystem = .gcj02

    // Edit location & route state
    @State private var bookmarkBeingEdited: EditableBookmark? = nil
    @State private var routeBeingEdited: SavedRoute? = nil
    @State private var listEditMode: EditMode = .inactive

    private var isReordering: Bool {
        listEditMode == .active
    }

    enum FavoriteTab: String, CaseIterable {
        case locations
        case routes

        var localizedTitle: String {
            switch self {
            case .locations: return String(localized: "Locations")
            case .routes: return String(localized: "Routes")
            }
        }
    }

    enum AddLocationMode: String, CaseIterable {
        case search
        case current
        case manual

        var localizedTitle: String {
            switch self {
            case .search: return String(localized: "Search")
            case .current: return String(localized: "Current")
            case .manual: return String(localized: "Manual")
            }
        }
    }

    let categoryIcons: [String: String] = [
        "Home": "house.fill",
        "Work": "briefcase.fill",
        "Gym": "figure.run",
        "School": "graduationcap.fill"
    ]

    var body: some View {
        NavigationView {
            ZStack {
                LinearGradient(colors: [Color.indigo.opacity(0.08), Color.black.opacity(0.03)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    Picker("Favorite Type", selection: $selectedTab) {
                        ForEach(FavoriteTab.allCases, id: \.self) { tab in
                            Text(tab.localizedTitle).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.vertical, 8)

                    if selectedTab == .locations {
                        locationsContent
                    } else {
                        routesContent
                    }
                }
            }
            .navigationTitle("Favorites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Close") {
                        isPresented = false
                    }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if (selectedTab == .locations ? bookmarks.count : savedRouteManager.routes.count) >= 2 {
                        Button(action: {
                            withAnimation {
                                listEditMode = isReordering ? .inactive : .active
                            }
                        }) {
                            Text(isReordering ? "Done" : "Sort")
                                .fontWeight(isReordering ? .semibold : .regular)
                        }
                    }

                    if selectedTab == .locations && !isReordering {
                        Button(action: {
                            addInputMode = hasActiveLocation ? .current : .search
                            resetAddFavoriteFields()
                            showAddSheet = true
                        }) {
                            Image(systemName: "plus.circle.fill")
                                .foregroundColor(.indigo)
                        }
                    }
                }
            }
            .onChange(of: selectedTab) { _ in
                listEditMode = .inactive
            }
            .sheet(isPresented: $showAddSheet) {
                addFavoriteSheet()
            }
            .sheet(item: $bookmarkBeingEdited) { editable in
                EditBookmarkSheet(
                    bookmark: editable,
                    currentLat: currentLat,
                    currentLong: currentLong,
                    hasActiveLocation: hasActiveLocation
                ) { updatedLat, updatedLon, updatedName in
                    _ = BookMarkUpdate(at: editable.index, lat: updatedLat, long: updatedLon, name: updatedName)
                    bookmarks = BookMarkRetrieve()
                }
            }
            .sheet(item: $routeBeingEdited) { route in
                EditRouteSheet(route: route) { updatedRoute in
                    savedRouteManager.update(updatedRoute)
                }
            }
            .onAppear {
                bookmarks = BookMarkRetrieve()
            }
        }
    }

    // MARK: - Locations Tab

    @ViewBuilder
    private var locationsContent: some View {
        if bookmarks.isEmpty {
            VStack(spacing: 16) {
                Spacer()
                Image(systemName: "star.slash")
                    .font(.system(size: 50))
                    .foregroundColor(.secondary.opacity(0.5))
                Text("No Favorites Yet")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.secondary)
                Text("Tap + to save the current location or enter coordinates manually.")
                    .font(.caption)
                    .foregroundColor(.secondary.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                Spacer()
            }
        } else {
            List {
                ForEach(Array(bookmarks.enumerated()), id: \.offset) { index, bookmark in
                    let name = bookmark["name"] as? String ?? String(localized: "Unknown")
                    let lat = bookmark["lat"] as? Double ?? 0
                    let long = bookmark["long"] as? Double ?? 0

                    Button(action: {
                        guard !isReordering else { return }
                        onSelectLocation(lat, long, name)
                        isPresented = false
                    }) {
                        HStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .fill(categoryColor(for: name).opacity(0.15))
                                    .frame(width: 44, height: 44)
                                Image(systemName: categoryIcons[name] ?? "mappin.circle.fill")
                                    .font(.system(size: 18))
                                    .foregroundColor(categoryColor(for: name))
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text(name)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(.primary)
                                Text("\(String(format: "%.6f", lat)), \(String(format: "%.6f", long))")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }

                            Spacer()

                            Image(systemName: "location.fill")
                                .font(.system(size: 14))
                                .foregroundColor(.indigo)
                                .padding(8)
                                .background(Color.indigo.opacity(0.1))
                                .clipShape(Circle())
                        }
                        .padding(.vertical, 4)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            deleteBookmark(at: index)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        Button {
                            bookmarkBeingEdited = EditableBookmark(index: index, name: name, lat: lat, long: long)
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        .tint(.indigo)
                    }
                    .contextMenu {
                        Button {
                            bookmarkBeingEdited = EditableBookmark(index: index, name: name, lat: lat, long: long)
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        if CoordTransform.isInMainlandChina(CLLocationCoordinate2D(latitude: lat, longitude: long)) {
                            Button {
                                convertLegacyBookmarkToWgs84(at: index)
                            } label: {
                                Label("Fix GCJ-02 Offset (Convert to WGS-84)", systemImage: "wand.and.stars")
                            }
                        }
                    }
                }
                .onMove { from, to in
                    bookmarks.move(fromOffsets: from, toOffset: to)
                    BookMarkMove(fromOffsets: from, toOffset: to)
                }
            }
            .environment(\.editMode, $listEditMode)
            .listStyle(.insetGrouped)
        }
    }

    // MARK: - Routes Tab

    @ViewBuilder
    private var routesContent: some View {
        SavedRoutesListView(
            savedRouteManager: savedRouteManager,
            editMode: $listEditMode,
            mode: .favorites { route, autoStart in
                onSelectRoute(route, autoStart)
                isPresented = false
            },
            onEditRoute: { route in
                routeBeingEdited = route
            }
        )
    }

    // MARK: - Add Favorite Sheet

    private var parsedManualCoordinate: CLLocationCoordinate2D? {
        let latText = manualLat.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
        let lonText = manualLon.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let latVal = Double(latText),
              let lonVal = Double(lonText),
              latVal >= -90 && latVal <= 90,
              lonVal >= -180 && lonVal <= 180 else {
            return nil
        }
        return CLLocationCoordinate2D(latitude: latVal, longitude: lonVal)
    }

    private var convertedManualWgs84: CLLocationCoordinate2D? {
        guard let raw = parsedManualCoordinate else { return nil }
        return CoordTransform.toWgs84(raw, from: manualCRS)
    }

    private var canSaveFavorite: Bool {
        guard !newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        switch addInputMode {
        case .search:
            return selectedSearchWgs84 != nil
        case .current:
            return hasActiveLocation || (currentLat != 0 || currentLong != 0)
        case .manual:
            return convertedManualWgs84 != nil
        }
    }

    @ViewBuilder
    private func addFavoriteSheet() -> some View {
        NavigationView {
            Form {
                Section(header: Text("Location Name")) {
                    TextField("e.g. Home, Work, Park...", text: $newName)
                }

                Section(header: Text("Input Method")) {
                    Picker("Input Method", selection: $addInputMode) {
                        ForEach(AddLocationMode.allCases, id: \.self) { mode in
                            Text(mode.localizedTitle).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if addInputMode == .search {
                    Section(header: Text("Search Location")) {
                        HStack {
                            TextField("Search address...", text: $addSearchText)
                                .onSubmit {
                                    performAddLocationSearch()
                                }
                            if !addSearchText.isEmpty {
                                Button(action: {
                                    addSearchText = ""
                                    addSearchResults = []
                                }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            if isAddSearching {
                                ProgressView()
                                    .scaleEffect(0.8)
                            } else {
                                Button(action: performAddLocationSearch) {
                                    Image(systemName: "magnifyingglass")
                                        .foregroundColor(.indigo)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        ForEach(Array(addSearchResults.prefix(8)), id: \.self) { item in
                            Button(action: {
                                selectSearchResult(item)
                            }) {
                                HStack(spacing: 10) {
                                    Image(systemName: "mappin.circle.fill")
                                        .foregroundColor(.indigo)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name ?? String(localized: "Unknown"))
                                            .font(.subheadline)
                                            .foregroundColor(.primary)
                                        if let addr = item.placemark.title, !addr.isEmpty {
                                            Text(addr)
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                }
                            }
                        }
                    }

                    if let wgs = selectedSearchWgs84, let raw = selectedSearchMapCoord {
                        Section(header: Text("Selected Location")) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(selectedSearchPlaceName)
                                    .font(.subheadline.weight(.semibold))
                                if !selectedSearchPlaceAddress.isEmpty {
                                    Text(selectedSearchPlaceAddress)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Text("\(String(format: "%.6f", wgs.latitude)), \(String(format: "%.6f", wgs.longitude))")
                                    .font(.system(size: 13, design: .monospaced))
                                    .foregroundColor(.indigo)
                                if !CoordTransform.isInMainlandChina(raw) {
                                    Text("Outside Mainland China detected — saved directly as WGS-84 without offset.")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                } else if addInputMode == .current {
                    Section(
                        header: Text("Current Location (WGS-84)"),
                        footer: Text("Your current simulated WGS-84 coordinates will be saved directly without extra offset.")
                    ) {
                        if hasActiveLocation || (currentLat != 0 || currentLong != 0) {
                            HStack {
                                Image(systemName: "mappin.circle.fill")
                                    .foregroundColor(.indigo)
                                Text("\(String(format: "%.6f", currentLat)), \(String(format: "%.6f", currentLong))")
                                    .font(.system(size: 14, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                        } else {
                            Text("No active simulated location yet. Tap on the map first or switch to Search / Manual.")
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                    }
                } else {
                    Section(header: Text("Quick Paste")) {
                        TextField("Paste lat, lon (e.g. 39.9042, 116.4074)", text: $pasteCoordinateText)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .onChange(of: pasteCoordinateText) { text in
                                if let parsed = CoordTransform.parseCoordinateString(text) {
                                    manualLat = String(format: "%.6f", parsed.lat)
                                    manualLon = String(format: "%.6f", parsed.lon)
                                }
                            }
                    }

                    Section(header: Text("Coordinates & Source CRS")) {
                        TextField("Latitude", text: $manualLat)
                            .keyboardType(.numbersAndPunctuation)
                        TextField("Longitude", text: $manualLon)
                            .keyboardType(.numbersAndPunctuation)

                        Picker("Coordinate System", selection: $manualCRS) {
                            ForEach(CoordinateSystem.allCases) { crs in
                                Text(crs.localizedDisplayName).tag(crs)
                            }
                        }
                    }

                    if let raw = parsedManualCoordinate, let wgs = convertedManualWgs84 {
                        Section(header: Text("Converted WGS-84 Preview")) {
                            Text("\(String(format: "%.6f", wgs.latitude)), \(String(format: "%.6f", wgs.longitude))")
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundColor(.indigo)

                            if manualCRS != .wgs84 && !CoordTransform.isInMainlandChina(raw) {
                                Text("Outside Mainland China detected — saved directly as WGS-84 without offset.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                Section {
                    Button(action: saveFavorite) {
                        HStack {
                            Image(systemName: "star.fill")
                            Text("Save Location")
                        }
                        .foregroundColor(canSaveFavorite ? .indigo : .gray)
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .disabled(!canSaveFavorite)
                }
            }
            .navigationTitle("Add Favorite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { showAddSheet = false }
                }
            }
        }
    }

    // MARK: - Actions

    private func performAddLocationSearch() {
        let query = addSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        isAddSearching = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        MKLocalSearch(request: request).start { response, _ in
            DispatchQueue.main.async {
                isAddSearching = false
                if let items = response?.mapItems, !items.isEmpty {
                    addSearchResults = items
                } else {
                    addSearchResults = []
                    UIApplication.shared.alert(body: String(localized: "No results found."))
                }
            }
        }
    }

    private func selectSearchResult(_ item: MKMapItem) {
        let raw = item.placemark.coordinate
        let wgs = CoordTransform.mapToWgs84(raw, mode: .current)
        selectedSearchMapCoord = raw
        selectedSearchWgs84 = wgs
        selectedSearchPlaceName = item.name ?? String(localized: "Selected")
        selectedSearchPlaceAddress = item.placemark.title ?? ""
        if newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let itemName = item.name, !itemName.isEmpty {
            newName = itemName
        }
        addSearchResults = []
    }

    private func resetAddFavoriteFields() {
        newName = ""
        addSearchText = ""
        addSearchResults = []
        isAddSearching = false
        selectedSearchMapCoord = nil
        selectedSearchWgs84 = nil
        selectedSearchPlaceName = ""
        selectedSearchPlaceAddress = ""
        pasteCoordinateText = ""
        manualLat = ""
        manualLon = ""
    }

    private func saveFavorite() {
        let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let targetLat: Double
        let targetLon: Double

        switch addInputMode {
        case .search:
            guard let wgs = selectedSearchWgs84 else { return }
            targetLat = wgs.latitude
            targetLon = wgs.longitude
        case .current:
            targetLat = currentLat
            targetLon = currentLong
        case .manual:
            guard let wgs = convertedManualWgs84 else { return }
            targetLat = wgs.latitude
            targetLon = wgs.longitude
        }

        _ = BookMarkSave(lat: targetLat, long: targetLon, name: trimmedName)
        bookmarks = BookMarkRetrieve()
        resetAddFavoriteFields()
        showAddSheet = false
        AlertKitAPI.present(title: String(localized: "Saved!"), icon: .done, style: .iOS17AppleMusic, haptic: .success)
    }

    private func convertLegacyBookmarkToWgs84(at index: Int) {
        var allBookmarks = BookMarkRetrieve()
        guard index < allBookmarks.count,
              let lat = allBookmarks[index]["lat"] as? Double,
              let long = allBookmarks[index]["long"] as? Double else {
            return
        }
        let wgs = CoordTransform.gcj02ToWgs84(CLLocationCoordinate2D(latitude: lat, longitude: long))
        allBookmarks[index]["lat"] = wgs.latitude
        allBookmarks[index]["long"] = wgs.longitude

        let sharedUserDefaults = UserDefaults(suiteName: sharedUserDefaultsSuiteName)
        sharedUserDefaults?.set(allBookmarks, forKey: "bookmarks")
        bookmarks = allBookmarks
        AlertKitAPI.present(
            title: String(localized: "Converted to WGS-84!"),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
    }

    private func deleteBookmark(at index: Int) {
        var allBookmarks = BookMarkRetrieve()
        guard index >= 0 && index < allBookmarks.count else { return }
        allBookmarks.remove(at: index)
        let sharedUserDefaults = UserDefaults(suiteName: sharedUserDefaultsSuiteName)
        sharedUserDefaults?.set(allBookmarks, forKey: "bookmarks")
        bookmarks = allBookmarks
    }

    private func categoryColor(for name: String) -> Color {
        switch name.lowercased() {
        case let n where n.contains("home") || n.contains("家"): return .green
        case let n where n.contains("work") || n.contains("公司"): return .blue
        case let n where n.contains("gym") || n.contains("健身"): return .orange
        case let n where n.contains("school") || n.contains("学校"): return .purple
        default: return .indigo
        }
    }
}

// MARK: - Shared Saved Routes List View

struct SavedRoutesListView: View {
    enum Mode {
        case favorites(onSelectRoute: (SavedRoute, Bool) -> Void)
        case picker(onPickRoute: (SavedRoute) -> Void)
    }

    @ObservedObject var savedRouteManager: SavedRouteManager = .shared
    @Binding var editMode: EditMode
    let mode: Mode
    let onEditRoute: (SavedRoute) -> Void

    private var isReordering: Bool {
        editMode == .active
    }

    private var emptySubtitle: LocalizedStringKey {
        switch mode {
        case .favorites:
            return "Open Route Navigation to calculate a route or import a GPX file, then tap Save."
        case .picker:
            return "Calculate a route or import a GPX file, then tap Save."
        }
    }

    var body: some View {
        Group {
            if savedRouteManager.routes.isEmpty {
                VStack(spacing: 16) {
                    Spacer()
                    Image(systemName: "map")
                        .font(.system(size: 50))
                        .foregroundColor(.secondary.opacity(0.5))
                    Text("No Saved Routes")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.secondary)
                    Text(emptySubtitle)
                        .font(.caption)
                        .foregroundColor(.secondary.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    Spacer()
                }
            } else {
                List {
                    ForEach(savedRouteManager.routes) { route in
                        routeRow(route)
                            .padding(.vertical, 4)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    savedRouteManager.delete(id: route.id)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                                Button {
                                    onEditRoute(route)
                                } label: {
                                    Label("Edit", systemImage: "pencil")
                                }
                                .tint(.indigo)
                            }
                            .contextMenu {
                                routeContextMenu(route)
                            }
                    }
                    .onMove { from, to in
                        savedRouteManager.move(fromOffsets: from, toOffset: to)
                    }
                }
                .environment(\.editMode, $editMode)
                .listStyle(.insetGrouped)
            }
        }
        .onChange(of: savedRouteManager.routes.count) { count in
            if count < 2 && editMode == .active {
                editMode = .inactive
            }
        }
    }

    @ViewBuilder
    private func routeRow(_ route: SavedRoute) -> some View {
        HStack(spacing: 12) {
            Button(action: {
                guard !isReordering else { return }
                switch mode {
                case .favorites(let onSelectRoute):
                    onSelectRoute(route, true)
                case .picker(let onPickRoute):
                    onPickRoute(route)
                }
            }) {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.indigo.opacity(0.15))
                            .frame(width: 44, height: 44)
                        Image(systemName: route.resolvedTravelMode.icon)
                            .font(.system(size: 18))
                            .foregroundColor(.indigo)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(route.name)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.primary)
                            Text(route.sourceType.localizedBadge)
                                .font(.system(size: 10, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.indigo.opacity(0.15))
                                .foregroundColor(.indigo)
                                .cornerRadius(4)
                        }

                        Text("\(route.distanceText) · \(route.resolvedTravelMode.localizedName) · \(route.coordinates.count) \(String(localized: "pts"))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)

            switch mode {
            case .favorites(let onSelectRoute):
                Button(action: {
                    guard !isReordering else { return }
                    onSelectRoute(route, false)
                }) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 14))
                        .foregroundColor(.orange)
                        .padding(8)
                        .background(Color.orange.opacity(0.12))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            case .picker:
                if !isReordering {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundColor(.indigo)
                }
            }
        }
    }

    @ViewBuilder
    private func routeContextMenu(_ route: SavedRoute) -> some View {
        switch mode {
        case .favorites(let onSelectRoute):
            Button {
                onSelectRoute(route, true)
            } label: {
                Label("Start Navigation", systemImage: "play.fill")
            }
            Button {
                onSelectRoute(route, false)
            } label: {
                Label("Open in Navigation Panel", systemImage: "slider.horizontal.3")
            }
            Button {
                onEditRoute(route)
            } label: {
                Label("Edit", systemImage: "pencil")
            }
        case .picker(let onPickRoute):
            Button {
                onPickRoute(route)
            } label: {
                Label("Open in Navigation Panel", systemImage: "arrow.down.circle.fill")
            }
            Button {
                onEditRoute(route)
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            Button(role: .destructive) {
                savedRouteManager.delete(id: route.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

// MARK: - Edit Location Sheet

struct EditableBookmark: Identifiable {
    let id = UUID()
    let index: Int
    let name: String
    let lat: Double
    let long: Double
}

private struct EditBookmarkSheet: View {
    let bookmark: EditableBookmark
    let currentLat: Double
    let currentLong: Double
    let hasActiveLocation: Bool
    let onSave: (Double, Double, String) -> Void

    @Environment(\.dismiss) private var dismiss

    enum CoordinateEditMode: String, CaseIterable {
        case coordinates
        case search

        var localizedTitle: String {
            switch self {
            case .coordinates: return String(localized: "Coordinates")
            case .search: return String(localized: "Search")
            }
        }
    }

    @State private var name: String
    @State private var editMode: CoordinateEditMode = .coordinates
    @State private var pasteText: String = ""
    @State private var latText: String
    @State private var lonText: String
    @State private var sourceCRS: CoordinateSystem = .wgs84

    @State private var searchText: String = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var isSearching: Bool = false
    @State private var selectedSearchMapCoord: CLLocationCoordinate2D? = nil
    @State private var selectedSearchWgs84: CLLocationCoordinate2D? = nil
    @State private var selectedSearchPlaceName: String = ""
    @State private var selectedSearchPlaceAddress: String = ""

    init(
        bookmark: EditableBookmark,
        currentLat: Double,
        currentLong: Double,
        hasActiveLocation: Bool,
        onSave: @escaping (Double, Double, String) -> Void
    ) {
        self.bookmark = bookmark
        self.currentLat = currentLat
        self.currentLong = currentLong
        self.hasActiveLocation = hasActiveLocation
        self.onSave = onSave
        _name = State(initialValue: bookmark.name)
        _latText = State(initialValue: String(format: "%.6f", bookmark.lat))
        _lonText = State(initialValue: String(format: "%.6f", bookmark.long))
    }

    private var parsedCoordinate: CLLocationCoordinate2D? {
        let latStr = latText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
        let lonStr = lonText.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let latVal = Double(latStr),
              let lonVal = Double(lonStr),
              latVal >= -90 && latVal <= 90,
              lonVal >= -180 && lonVal <= 180 else {
            return nil
        }
        return CLLocationCoordinate2D(latitude: latVal, longitude: lonVal)
    }

    private var convertedWgs84: CLLocationCoordinate2D? {
        guard let raw = parsedCoordinate else { return nil }
        return CoordTransform.toWgs84(raw, from: sourceCRS)
    }

    private var targetWgs84: CLLocationCoordinate2D? {
        switch editMode {
        case .coordinates:
            return convertedWgs84
        case .search:
            return selectedSearchWgs84 ?? convertedWgs84
        }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && targetWgs84 != nil
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Location Name")) {
                    TextField("e.g. Home, Work, Park...", text: $name)
                }

                Section(header: Text("Edit Location")) {
                    Picker("Input Method", selection: $editMode) {
                        ForEach(CoordinateEditMode.allCases, id: \.self) { mode in
                            Text(mode.localizedTitle).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if editMode == .coordinates {
                    Section(header: Text("Quick Paste")) {
                        TextField("Paste lat, lon (e.g. 39.9042, 116.4074)", text: $pasteText)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .onChange(of: pasteText) { text in
                                if let parsed = CoordTransform.parseCoordinateString(text) {
                                    latText = String(format: "%.6f", parsed.lat)
                                    lonText = String(format: "%.6f", parsed.lon)
                                }
                            }
                    }

                    Section(header: Text("Coordinates & Source CRS")) {
                        TextField("Latitude", text: $latText)
                            .keyboardType(.numbersAndPunctuation)
                        TextField("Longitude", text: $lonText)
                            .keyboardType(.numbersAndPunctuation)

                        Picker("Coordinate System", selection: $sourceCRS) {
                            ForEach(CoordinateSystem.allCases) { crs in
                                Text(crs.localizedDisplayName).tag(crs)
                            }
                        }

                        if hasActiveLocation || (currentLat != 0 || currentLong != 0) {
                            Button(action: {
                                sourceCRS = .wgs84
                                latText = String(format: "%.6f", currentLat)
                                lonText = String(format: "%.6f", currentLong)
                            }) {
                                Label("Use Current Simulated Location", systemImage: "location.fill")
                                    .foregroundColor(.indigo)
                            }
                        }
                    }

                    if let raw = parsedCoordinate, let wgs = convertedWgs84 {
                        Section(header: Text("Converted WGS-84 Preview")) {
                            Text("\(String(format: "%.6f", wgs.latitude)), \(String(format: "%.6f", wgs.longitude))")
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundColor(.indigo)
                            if sourceCRS != .wgs84 && !CoordTransform.isInMainlandChina(raw) {
                                Text("Outside Mainland China detected — saved directly as WGS-84 without offset.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                } else {
                    Section(header: Text("Search Location")) {
                        HStack {
                            TextField("Search address...", text: $searchText)
                                .onSubmit { performSearch() }
                            if !searchText.isEmpty {
                                Button(action: {
                                    searchText = ""
                                    searchResults = []
                                }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            if isSearching {
                                ProgressView()
                                    .scaleEffect(0.8)
                            } else {
                                Button(action: performSearch) {
                                    Image(systemName: "magnifyingglass")
                                        .foregroundColor(.indigo)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        ForEach(Array(searchResults.prefix(8)), id: \.self) { item in
                            Button(action: {
                                selectSearchResult(item)
                            }) {
                                HStack(spacing: 10) {
                                    Image(systemName: "mappin.circle.fill")
                                        .foregroundColor(.indigo)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name ?? String(localized: "Unknown"))
                                            .font(.subheadline)
                                            .foregroundColor(.primary)
                                        if let addr = item.placemark.title, !addr.isEmpty {
                                            Text(addr)
                                                .font(.caption2)
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer()
                                }
                            }
                        }
                    }

                    if let wgs = selectedSearchWgs84, let raw = selectedSearchMapCoord {
                        Section(header: Text("Selected Location")) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(selectedSearchPlaceName)
                                    .font(.subheadline.weight(.semibold))
                                if !selectedSearchPlaceAddress.isEmpty {
                                    Text(selectedSearchPlaceAddress)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Text("\(String(format: "%.6f", wgs.latitude)), \(String(format: "%.6f", wgs.longitude))")
                                    .font(.system(size: 13, design: .monospaced))
                                    .foregroundColor(.indigo)
                                if !CoordTransform.isInMainlandChina(raw) {
                                    Text("Outside Mainland China detected — saved directly as WGS-84 without offset.")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                            if !selectedSearchPlaceName.isEmpty && name != selectedSearchPlaceName {
                                Button("Use Place Name") {
                                    name = selectedSearchPlaceName
                                }
                                .foregroundColor(.indigo)
                            }
                        }
                    }
                }

                Section {
                    Button(action: commitSave) {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                            Text("Save Changes")
                        }
                        .foregroundColor(canSave ? .indigo : .gray)
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .disabled(!canSave)
                }
            }
            .navigationTitle("Edit Location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func performSearch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        isSearching = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        MKLocalSearch(request: request).start { response, _ in
            DispatchQueue.main.async {
                isSearching = false
                if let items = response?.mapItems, !items.isEmpty {
                    searchResults = items
                } else {
                    searchResults = []
                    UIApplication.shared.alert(body: String(localized: "No results found."))
                }
            }
        }
    }

    private func selectSearchResult(_ item: MKMapItem) {
        let raw = item.placemark.coordinate
        let wgs = CoordTransform.mapToWgs84(raw, mode: .current)
        selectedSearchMapCoord = raw
        selectedSearchWgs84 = wgs
        selectedSearchPlaceName = item.name ?? String(localized: "Selected")
        selectedSearchPlaceAddress = item.placemark.title ?? ""
        sourceCRS = .wgs84
        latText = String(format: "%.6f", wgs.latitude)
        lonText = String(format: "%.6f", wgs.longitude)
        searchResults = []
    }

    private func commitSave() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let wgs = targetWgs84 else { return }
        onSave(wgs.latitude, wgs.longitude, trimmed)
        dismiss()
        AlertKitAPI.present(title: String(localized: "Saved!"), icon: .done, style: .iOS17AppleMusic, haptic: .success)
    }
}

// MARK: - Edit Route Sheet

struct EditRouteSheet: View {
    let route: SavedRoute
    let onSave: (SavedRoute) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var startName: String
    @State private var endName: String
    @State private var travelMode: TravelMode
    @State private var speedMultiplier: Double

    @State private var workingSourceType: RouteSourceType
    @State private var workingDistance: Double
    @State private var workingCoordinates: [CodableCoordinate]

    // Recalculate path state
    @State private var isRecalculateExpanded: Bool = false
    @State private var startSearchText: String
    @State private var endSearchText: String
    @State private var startSearchResults: [MKMapItem] = []
    @State private var endSearchResults: [MKMapItem] = []
    @State private var isSearchingStart: Bool = false
    @State private var isSearchingEnd: Bool = false
    @State private var recalcStartCoord: CLLocationCoordinate2D?
    @State private var recalcEndCoord: CLLocationCoordinate2D?
    @State private var isCalculating: Bool = false
    @State private var recalcCandidates: [RouteOption] = []
    @State private var selectedCandidateIndex: Int = 0
    @State private var pathUpdated: Bool = false
    @State private var recalcError: String? = nil
    @State private var favoritePickerTarget: FavoritePickerTarget? = nil

    init(route: SavedRoute, onSave: @escaping (SavedRoute) -> Void) {
        self.route = route
        self.onSave = onSave
        _name = State(initialValue: route.name)
        _startName = State(initialValue: route.startName)
        _endName = State(initialValue: route.endName)
        _travelMode = State(initialValue: route.resolvedTravelMode)
        _speedMultiplier = State(initialValue: min(max(route.speedMultiplier, 0.1), 10.0))
        _workingSourceType = State(initialValue: route.sourceType)
        _workingDistance = State(initialValue: route.distance)
        _workingCoordinates = State(initialValue: route.coordinates)
        _startSearchText = State(initialValue: route.startName)
        _endSearchText = State(initialValue: route.endName)
        _recalcStartCoord = State(initialValue: route.coordinates.first.map { CoordTransform.wgs84ToMap($0.clCoordinate, mode: .current) })
        _recalcEndCoord = State(initialValue: route.coordinates.last.map { CoordTransform.wgs84ToMap($0.clCoordinate, mode: .current) })
    }

    private var workingDistanceText: String {
        if workingDistance >= 1000 {
            return String(format: "%.1f km", workingDistance / 1000.0)
        }
        return String(format: "%.0f m", workingDistance)
    }

    private var estimatedTimeText: String {
        let effectiveSpeed = max(travelMode.speed * speedMultiplier, 0.1)
        let totalSeconds = workingDistance / effectiveSpeed
        let minutes = Int(totalSeconds / 60)
        let seconds = Int(totalSeconds) % 60
        return minutes > 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m \(seconds)s"
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && workingCoordinates.count >= 2
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Route Info")) {
                    TextField("Route Name", text: $name)
                    TextField("Start Point Name", text: $startName)
                    TextField("Destination Name", text: $endName)
                }

                Section(header: Text("Navigation Settings")) {
                    Picker("Travel Mode", selection: $travelMode) {
                        ForEach(TravelMode.allCases, id: \.self) { mode in
                            Text(mode.localizedName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Default Speed")
                            Spacer()
                            Text("\(String(format: "%.1f", speedMultiplier))x (\(travelMode.formattedSpeed(multiplier: speedMultiplier)))")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        Slider(value: $speedMultiplier, in: 0.1...10.0, step: 0.1)
                    }
                    .padding(.vertical, 4)

                    HStack {
                        Text("Estimated Time")
                        Spacer()
                        Text(estimatedTimeText)
                            .foregroundColor(.accentColor)
                    }
                }

                Section(
                    header: Text("Recalculate Route Path"),
                    footer: Text("Recalculating with Apple Maps will replace the saved route trajectory.")
                ) {
                    DisclosureGroup("Search New Endpoints & Recalculate", isExpanded: $isRecalculateExpanded) {
                        // Start search
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Start Point")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.green)
                                Spacer()
                                Button(action: {
                                    favoritePickerTarget = .start
                                }) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "star.fill")
                                            .font(.caption2)
                                        Text("Favorites")
                                            .font(.caption.weight(.medium))
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule()
                                            .fill(Color.orange.opacity(0.15))
                                    )
                                    .foregroundColor(.orange)
                                }
                                .buttonStyle(.plain)
                            }
                            HStack {
                                TextField("Search start point...", text: $startSearchText)
                                    .onSubmit { searchEndpoint(isStart: true) }
                                if isSearchingStart {
                                    ProgressView().scaleEffect(0.8)
                                } else {
                                    Button(action: { searchEndpoint(isStart: true) }) {
                                        Image(systemName: "magnifyingglass")
                                            .foregroundColor(.indigo)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            if let coord = recalcStartCoord {
                                Text(String(format: "%.5f, %.5f", coord.latitude, coord.longitude))
                                    .font(.caption2.monospaced())
                                    .foregroundColor(.secondary)
                            }
                            ForEach(Array(startSearchResults.prefix(5)), id: \.self) { item in
                                Button(action: { selectEndpoint(item, isStart: true) }) {
                                    endpointResultRow(item, color: .green)
                                }
                            }
                        }
                        .padding(.vertical, 4)

                        // End search
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Destination")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.red)
                                Spacer()
                                Button(action: {
                                    favoritePickerTarget = .end
                                }) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "star.fill")
                                            .font(.caption2)
                                        Text("Favorites")
                                            .font(.caption.weight(.medium))
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule()
                                            .fill(Color.orange.opacity(0.15))
                                    )
                                    .foregroundColor(.orange)
                                }
                                .buttonStyle(.plain)
                            }
                            HStack {
                                TextField("Search destination...", text: $endSearchText)
                                    .onSubmit { searchEndpoint(isStart: false) }
                                if isSearchingEnd {
                                    ProgressView().scaleEffect(0.8)
                                } else {
                                    Button(action: { searchEndpoint(isStart: false) }) {
                                        Image(systemName: "magnifyingglass")
                                            .foregroundColor(.indigo)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            if let coord = recalcEndCoord {
                                Text(String(format: "%.5f, %.5f", coord.latitude, coord.longitude))
                                    .font(.caption2.monospaced())
                                    .foregroundColor(.secondary)
                            }
                            ForEach(Array(endSearchResults.prefix(5)), id: \.self) { item in
                                Button(action: { selectEndpoint(item, isStart: false) }) {
                                    endpointResultRow(item, color: .red)
                                }
                            }
                        }
                        .padding(.vertical, 4)

                        Button(action: recalculateDirections) {
                            HStack {
                                if isCalculating {
                                    ProgressView().scaleEffect(0.8)
                                } else {
                                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill")
                                }
                                Text(isCalculating ? String(localized: "Recalculating...") : String(localized: "Recalculate Route"))
                            }
                            .foregroundColor((recalcStartCoord != nil && recalcEndCoord != nil && !isCalculating) ? .indigo : .gray)
                        }
                        .disabled(recalcStartCoord == nil || recalcEndCoord == nil || isCalculating)

                        if let err = recalcError {
                            Text(err)
                                .font(.caption)
                                .foregroundColor(.red)
                        }

                        if !recalcCandidates.isEmpty {
                            ForEach(Array(recalcCandidates.enumerated()), id: \.element.id) { idx, option in
                                Button(action: { applyCandidate(at: idx) }) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(option.name)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundColor(.primary)
                                            Text("\(option.distanceText) · \(option.etaText)")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                        Spacer()
                                        if selectedCandidateIndex == idx {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundColor(.indigo)
                                        }
                                    }
                                }
                            }
                        }

                        if pathUpdated {
                            Label("Route path updated", systemImage: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundColor(.green)
                        }
                    }
                }

                Section(header: Text("Current Path Summary")) {
                    HStack {
                        Text("Source")
                        Spacer()
                        Text(workingSourceType.localizedBadge)
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Distance")
                        Spacer()
                        Text(workingDistanceText)
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Points")
                        Spacer()
                        Text("\(workingCoordinates.count) \(String(localized: "pts"))")
                            .foregroundColor(.secondary)
                    }
                }

                Section {
                    Button(action: commitSave) {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                            Text("Save Changes")
                        }
                        .foregroundColor(canSave ? .indigo : .gray)
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .disabled(!canSave)
                }
            }
            .navigationTitle("Edit Route")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
            .sheet(item: $favoritePickerTarget) { target in
                FavoriteLocationPickerSheet(
                    title: target == .start ? String(localized: "Select Start Point") : String(localized: "Select Destination"),
                    accentColor: target == .start ? .green : .red
                ) { item in
                    selectFavoriteEndpoint(item, target: target)
                }
            }
        }
    }

    @ViewBuilder
    private func endpointResultRow(_ item: MKMapItem, color: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "mappin.circle.fill")
                .foregroundColor(color)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name ?? String(localized: "Unknown"))
                    .font(.caption.weight(.medium))
                    .foregroundColor(.primary)
                if let addr = item.placemark.title, !addr.isEmpty {
                    Text(addr)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
    }

    private func searchEndpoint(isStart: Bool) {
        let query = (isStart ? startSearchText : endSearchText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        if isStart { isSearchingStart = true } else { isSearchingEnd = true }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        MKLocalSearch(request: request).start { response, _ in
            DispatchQueue.main.async {
                if isStart { isSearchingStart = false } else { isSearchingEnd = false }
                let items = response?.mapItems ?? []
                if isStart { startSearchResults = items } else { endSearchResults = items }
            }
        }
    }

    private func selectEndpoint(_ item: MKMapItem, isStart: Bool) {
        let coord = item.placemark.coordinate
        let placeName = item.name ?? ""
        if isStart {
            recalcStartCoord = coord
            startSearchText = placeName
            if !placeName.isEmpty { startName = placeName }
            startSearchResults = []
        } else {
            recalcEndCoord = coord
            endSearchText = placeName
            if !placeName.isEmpty { endName = placeName }
            endSearchResults = []
        }
        recalcError = nil
    }

    private func selectFavoriteEndpoint(_ item: SavedLocationItem, target: FavoritePickerTarget) {
        let mapCoord = CoordTransform.wgs84ToMap(CLLocationCoordinate2D(latitude: item.lat, longitude: item.long), mode: .current)
        if target == .start {
            recalcStartCoord = mapCoord
            startSearchText = item.name
            if !item.name.isEmpty { startName = item.name }
            startSearchResults = []
        } else {
            recalcEndCoord = mapCoord
            endSearchText = item.name
            if !item.name.isEmpty { endName = item.name }
            endSearchResults = []
        }
        recalcError = nil
    }

    private func recalculateDirections() {
        guard let start = recalcStartCoord, let end = recalcEndCoord else { return }
        isCalculating = true
        recalcError = nil

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: end))
        request.transportType = travelMode.transportType
        request.requestsAlternateRoutes = true

        MKDirections(request: request).calculate { response, error in
            DispatchQueue.main.async {
                isCalculating = false
                if let error = error {
                    recalcError = String(localized: "Route error: \(error.localizedDescription)")
                    return
                }
                guard let routes = response?.routes, !routes.isEmpty else {
                    recalcError = String(localized: "No route found")
                    return
                }
                recalcCandidates = routes.enumerated().map { RouteOption(route: $0.element, index: $0.offset) }
                applyCandidate(at: 0)
            }
        }
    }

    private func applyCandidate(at index: Int) {
        guard index < recalcCandidates.count else { return }
        selectedCandidateIndex = index
        let mkRoute = recalcCandidates[index].route
        let count = mkRoute.polyline.pointCount
        guard count >= 2 else { return }

        var mapCoords = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: count)
        mkRoute.polyline.getCoordinates(&mapCoords, range: NSRange(location: 0, length: count))

        let wgsCoords = mapCoords.map { CoordTransform.mapToWgs84($0, mode: .current) }
        workingCoordinates = wgsCoords.map { CodableCoordinate($0) }
        workingDistance = mkRoute.distance
        workingSourceType = .appleMaps
        pathUpdated = true
    }

    private func commitSave() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, workingCoordinates.count >= 2 else { return }
        let updated = SavedRoute(
            id: route.id,
            name: trimmedName,
            startName: startName.trimmingCharacters(in: .whitespacesAndNewlines),
            endName: endName.trimmingCharacters(in: .whitespacesAndNewlines),
            sourceType: workingSourceType,
            travelMode: travelMode.rawValue,
            speedMultiplier: speedMultiplier,
            distance: workingDistance,
            coordinates: workingCoordinates,
            createdAt: route.createdAt
        )
        onSave(updated)
        dismiss()
        AlertKitAPI.present(title: String(localized: "Saved!"), icon: .done, style: .iOS17AppleMusic, haptic: .success)
    }
}
