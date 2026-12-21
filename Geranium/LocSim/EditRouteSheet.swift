//
//  EditRouteSheet.swift
//  Andromeda
//

import SwiftUI
import MapKit
import AlertKit
import AndromedaCore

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
    @StateObject private var startPlace: PlaceInputModel
    @StateObject private var endPlace: PlaceInputModel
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
        _startPlace = StateObject(wrappedValue: PlaceInputModel(
            name: route.startName,
            coordinate: route.coordinates.first?.clCoordinate
        ))
        _endPlace = StateObject(wrappedValue: PlaceInputModel(
            name: route.endName,
            coordinate: route.coordinates.last?.clCoordinate
        ))
    }

    private var workingDistanceText: String {
        if workingDistance >= 1000 {
            return String(format: "%.1f km", workingDistance / 1000.0)
        }
        return String(format: "%.0f m", workingDistance)
    }

    private var estimatedTimeText: String {
        let effectiveSpeed = SpeedModel.effectiveSpeed(mode: travelMode, speedMultiplier: speedMultiplier)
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
                        PlacePicker(
                            title: String(localized: "Start Point"),
                            icon: "play.circle.fill",
                            tint: .green,
                            defaultName: "",
                            model: startPlace,
                            onPickFavorite: { favoritePickerTarget = .start }
                        )

                        PlacePicker(
                            title: String(localized: "Destination"),
                            icon: "flag.checkered.circle.fill",
                            tint: .red,
                            defaultName: "",
                            model: endPlace,
                            onPickFavorite: { favoritePickerTarget = .end }
                        )

                        Button(action: recalculateDirections) {
                            HStack {
                                if isCalculating {
                                    ProgressView().scaleEffect(0.8)
                                } else {
                                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill")
                                }
                                Text(isCalculating ? String(localized: "Recalculating...") : String(localized: "Recalculate Route"))
                            }
                            .foregroundColor((startPlace.coordinate != nil && endPlace.coordinate != nil && !isCalculating) ? .indigo : .gray)
                        }
                        .disabled(startPlace.coordinate == nil || endPlace.coordinate == nil || isCalculating)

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
                    let place = target == .start ? startPlace : endPlace
                    place.select(
                        coordinate: CLLocationCoordinate2D(latitude: item.lat, longitude: item.long),
                        name: item.name
                    )
                }
            }
            .onChange(of: startPlace.selectionVersion) { _ in
                handleEndpointSelection(.start)
            }
            .onChange(of: endPlace.selectionVersion) { _ in
                handleEndpointSelection(.end)
            }
        }
    }

    private func handleEndpointSelection(_ target: FavoritePickerTarget) {
        let place = target == .start ? startPlace : endPlace
        if !place.name.isEmpty {
            if target == .start {
                startName = place.name
            } else {
                endName = place.name
            }
        }
        recalcError = nil
    }

    private func recalculateDirections() {
        guard let startWgs = startPlace.coordinate, let endWgs = endPlace.coordinate else { return }
        let start = CoordTransform.wgs84ToMap(startWgs, mode: .current)
        let end = CoordTransform.wgs84ToMap(endWgs, mode: .current)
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
