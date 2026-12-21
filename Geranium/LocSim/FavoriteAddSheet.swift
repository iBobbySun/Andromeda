//
//  FavoriteAddSheet.swift
//  Andromeda
//

import SwiftUI
import MapKit
import AndromedaCore

struct FavoriteAddSheet: View {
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

    let currentLat: Double
    let currentLong: Double
    let hasActiveLocation: Bool
    let onSave: (FavoritePlace) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var placeModel = PlaceInputModel(manualCRS: .gcj02)
    @State private var name = ""
    @State private var inputMode: AddLocationMode
    @State private var pasteCoordinateText = ""

    init(
        currentLat: Double,
        currentLong: Double,
        hasActiveLocation: Bool,
        initialMode: AddLocationMode,
        onSave: @escaping (FavoritePlace) -> Void
    ) {
        self.currentLat = currentLat
        self.currentLong = currentLong
        self.hasActiveLocation = hasActiveLocation
        self.onSave = onSave
        _inputMode = State(initialValue: initialMode)
    }

    private var canSave: Bool {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        switch inputMode {
        case .search:
            return placeModel.coordinate != nil
        case .current:
            return hasActiveLocation || (currentLat != 0 || currentLong != 0)
        case .manual:
            return placeModel.convertedManualWGS84 != nil
        }
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Location Name")) {
                    TextField("e.g. Home, Work, Park...", text: $name)
                }

                Section(header: Text("Input Method")) {
                    Picker("Input Method", selection: $inputMode) {
                        ForEach(AddLocationMode.allCases, id: \.self) { mode in
                            Text(mode.localizedTitle).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if inputMode == .search {
                    Section(header: Text("Search Location")) {
                        HStack {
                            TextField("Search address...", text: $placeModel.query)
                                .onSubmit {
                                    placeModel.search()
                                }
                            if !placeModel.query.isEmpty {
                                Button(action: {
                                    placeModel.query = ""
                                    placeModel.results = []
                                }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            if placeModel.isSearching {
                                ProgressView()
                                    .scaleEffect(0.8)
                            } else {
                                Button(action: { placeModel.search() }) {
                                    Image(systemName: "magnifyingglass")
                                        .foregroundColor(.indigo)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        ForEach(Array(placeModel.results.prefix(8)), id: \.self) { item in
                            Button(action: {
                                placeModel.select(mapItem: item, defaultName: "")
                                if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                   !placeModel.name.isEmpty {
                                    name = placeModel.name
                                }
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

                    if let wgs = placeModel.coordinate {
                        Section(header: Text("Selected Location")) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(placeModel.name.isEmpty ? String(localized: "Selected") : placeModel.name)
                                    .font(.subheadline.weight(.semibold))
                                if !placeModel.selectedAddress.isEmpty {
                                    Text(placeModel.selectedAddress)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Text("\(String(format: "%.6f", wgs.latitude)), \(String(format: "%.6f", wgs.longitude))")
                                    .font(.system(size: 13, design: .monospaced))
                                    .foregroundColor(.indigo)
                                if let raw = placeModel.mapCoordinate, !CoordTransform.isInMainlandChina(raw) {
                                    Text("Outside Mainland China detected — saved directly as WGS-84 without offset.")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                } else if inputMode == .current {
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
                                    placeModel.manualLat = String(format: "%.6f", parsed.lat)
                                    placeModel.manualLon = String(format: "%.6f", parsed.lon)
                                }
                            }
                    }

                    Section(header: Text("Coordinates & Source CRS")) {
                        TextField("Latitude", text: $placeModel.manualLat)
                            .keyboardType(.numbersAndPunctuation)
                        TextField("Longitude", text: $placeModel.manualLon)
                            .keyboardType(.numbersAndPunctuation)

                        Picker("Coordinate System", selection: $placeModel.manualCRS) {
                            ForEach(CoordinateSystem.allCases) { crs in
                                Text(crs.localizedDisplayName).tag(crs)
                            }
                        }
                    }

                    if let raw = placeModel.parsedManualCoordinate, let wgs = placeModel.convertedManualWGS84 {
                        Section(header: Text("Converted WGS-84 Preview")) {
                            Text("\(String(format: "%.6f", wgs.latitude)), \(String(format: "%.6f", wgs.longitude))")
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundColor(.indigo)

                            if placeModel.manualCRS != .wgs84 && !CoordTransform.isInMainlandChina(raw) {
                                Text("Outside Mainland China detected — saved directly as WGS-84 without offset.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                Section {
                    Button(action: save) {
                        HStack {
                            Image(systemName: "star.fill")
                            Text("Save Location")
                        }
                        .foregroundColor(canSave ? .indigo : .gray)
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                    .disabled(!canSave)
                }
            }
            .navigationTitle("Add Favorite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let target: CLLocationCoordinate2D
        switch inputMode {
        case .search:
            guard let wgs = placeModel.coordinate else { return }
            target = wgs
        case .current:
            target = CLLocationCoordinate2D(latitude: currentLat, longitude: currentLong)
        case .manual:
            guard let wgs = placeModel.convertedManualWGS84 else { return }
            target = wgs
        }

        onSave(FavoritePlace(name: trimmedName, latitude: target.latitude, longitude: target.longitude))
        dismiss()
    }
}
