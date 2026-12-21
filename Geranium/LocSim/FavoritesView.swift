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
    @State private var bookmarks: [FavoritePlace] = []
    @State private var showAddSheet = false
    @State private var editingBookmarkIndex: Int? = nil

    // Edit route state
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
                FavoriteAddSheet(
                    currentLat: currentLat,
                    currentLong: currentLong,
                    hasActiveLocation: hasActiveLocation,
                    initialMode: hasActiveLocation ? .current : .search
                ) { place in
                    FavoriteStore.shared.add(place)
                    successVibrate()
                    bookmarks = FavoriteStore.shared.load()
                    AlertKitAPI.present(title: String(localized: "Saved!"), icon: .done, style: .iOS17AppleMusic, haptic: .success)
                }
            }
            .sheet(isPresented: Binding(
                get: { editingBookmarkIndex != nil },
                set: { presented in
                    if !presented {
                        editingBookmarkIndex = nil
                    }
                }
            )) {
                if let index = editingBookmarkIndex, index >= 0, index < bookmarks.count {
                    EditBookmarkSheet(
                        place: bookmarks[index],
                        currentLat: currentLat,
                        currentLong: currentLong,
                        hasActiveLocation: hasActiveLocation
                    ) { updated in
                        _ = FavoriteStore.shared.update(at: index, with: updated)
                        successVibrate()
                        bookmarks = FavoriteStore.shared.load()
                    }
                }
            }
            .sheet(item: $routeBeingEdited) { route in
                EditRouteSheet(route: route) { updatedRoute in
                    savedRouteManager.update(updatedRoute)
                }
            }
            .onAppear {
                bookmarks = FavoriteStore.shared.load()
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
                    let name = bookmark.name
                    let lat = bookmark.latitude
                    let long = bookmark.longitude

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
                            editingBookmarkIndex = index
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        .tint(.indigo)
                    }
                    .contextMenu {
                        Button {
                            editingBookmarkIndex = index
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
                    FavoriteStore.shared.move(fromOffsets: from, toOffset: to)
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

    // MARK: - Actions

    private func convertLegacyBookmarkToWgs84(at index: Int) {
        let allBookmarks = FavoriteStore.shared.load()
        guard index >= 0, index < allBookmarks.count else { return }
        let existing = allBookmarks[index]
        let wgs = CoordTransform.gcj02ToWgs84(CLLocationCoordinate2D(latitude: existing.latitude, longitude: existing.longitude))
        _ = FavoriteStore.shared.update(
            at: index,
            with: FavoritePlace(name: existing.name, latitude: wgs.latitude, longitude: wgs.longitude)
        )
        bookmarks = FavoriteStore.shared.load()
        AlertKitAPI.present(
            title: String(localized: "Converted to WGS-84!"),
            icon: .done,
            style: .iOS17AppleMusic,
            haptic: .success
        )
    }

    private func deleteBookmark(at index: Int) {
        guard FavoriteStore.shared.delete(at: index) else { return }
        bookmarks = FavoriteStore.shared.load()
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
