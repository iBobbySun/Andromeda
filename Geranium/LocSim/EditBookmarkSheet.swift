//
//  EditBookmarkSheet.swift
//  Andromeda
//

import SwiftUI
import MapKit
import AlertKit
import AndromedaCore

struct EditBookmarkSheet: View {
    let place: FavoritePlace
    let currentLat: Double
    let currentLong: Double
    let hasActiveLocation: Bool
    let onSave: (FavoritePlace) -> Void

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

    @StateObject private var placeModel: PlaceInputModel
    @State private var name: String
    @State private var editMode: CoordinateEditMode = .coordinates
    @State private var pasteText: String = ""

    init(
        place: FavoritePlace,
        currentLat: Double,
        currentLong: Double,
        hasActiveLocation: Bool,
        onSave: @escaping (FavoritePlace) -> Void
    ) {
        self.place = place
        self.currentLat = currentLat
        self.currentLong = currentLong
        self.hasActiveLocation = hasActiveLocation
        self.onSave = onSave
        _placeModel = StateObject(wrappedValue: PlaceInputModel(
            name: place.name,
            coordinate: nil,
            manualLat: String(format: "%.6f", place.latitude),
            manualLon: String(format: "%.6f", place.longitude)
        ))
        _name = State(initialValue: place.name)
    }

    private var targetWgs84: CLLocationCoordinate2D? {
        switch editMode {
        case .coordinates:
            return placeModel.convertedManualWGS84
        case .search:
            return placeModel.coordinate ?? placeModel.convertedManualWGS84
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

                        if hasActiveLocation || (currentLat != 0 || currentLong != 0) {
                            Button(action: {
                                placeModel.manualCRS = .wgs84
                                placeModel.manualLat = String(format: "%.6f", currentLat)
                                placeModel.manualLon = String(format: "%.6f", currentLong)
                            }) {
                                Label("Use Current Simulated Location", systemImage: "location.fill")
                                    .foregroundColor(.indigo)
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
                } else {
                    Section(header: Text("Search Location")) {
                        HStack {
                            TextField("Search address...", text: $placeModel.query)
                                .onSubmit { placeModel.search() }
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
                                placeModel.manualCRS = .wgs84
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
                            if !placeModel.name.isEmpty && name != placeModel.name {
                                Button("Use Place Name") {
                                    name = placeModel.name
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

    private func commitSave() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let wgs = targetWgs84 else { return }
        onSave(FavoritePlace(name: trimmed, latitude: wgs.latitude, longitude: wgs.longitude))
        dismiss()
        AlertKitAPI.present(title: String(localized: "Saved!"), icon: .done, style: .iOS17AppleMusic, haptic: .success)
    }
}
