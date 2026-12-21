//
//  ScheduledLocationEditor.swift
//  Andromeda
//

import SwiftUI
import MapKit
import CoreLocation
import Combine
import AndromedaCore

struct ScheduledLocationEditor: View {
    private enum EditorSheet: Identifiable {
        case singleFavorite
        case routeStartFavorite
        case routeEndFavorite

        var id: String {
            switch self {
            case .singleFavorite: return "singleFavorite"
            case .routeStartFavorite: return "routeStartFavorite"
            case .routeEndFavorite: return "routeEndFavorite"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss

    let onSave: (ScheduledLocation, [CLLocationCoordinate2D]?, [UUID]) -> Void

    @StateObject private var model: ScheduledLocationEditorModel

    // Consolidated modal sheet state (avoids multi-.sheet conflicts on iOS 15/16)
    @State private var activeSheet: EditorSheet? = nil

    init(
        task: ScheduledLocation?,
        existingTasks: [ScheduledLocation],
        isRunningTask: Bool = false,
        currentLat: Double,
        currentLong: Double,
        hasActiveLocation: Bool,
        currentAltitude: Double,
        onSave: @escaping (ScheduledLocation, [CLLocationCoordinate2D]?, [UUID]) -> Void
    ) {
        self.onSave = onSave
        _model = StateObject(wrappedValue: ScheduledLocationEditorModel(
            task: task,
            existingTasks: existingTasks,
            isRunningTask: isRunningTask,
            currentLat: currentLat,
            currentLong: currentLong,
            hasActiveLocation: hasActiveLocation,
            currentAltitude: currentAltitude
        ))
    }

    var body: some View {
        NavigationView {
            Form {
                if model.isRunningTask {
                    Section {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "info.circle.fill")
                                .foregroundColor(.blue)
                            Text("This scheduled route is currently running. Only the name, speed, and stop-on-arrival setting can be modified now. Stop the task first to edit points, travel mode, or schedule time.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section(header: Text("Task")) {
                    TextField("Name (e.g. Office)", text: $model.name)
                    Picker("Action", selection: $model.action) {
                        ForEach(ScheduledAction.allCases) { item in
                            Text(item.localizedTitle).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(model.isRunningTask)
                }

                if model.action == .setLocation {
                    locationSection
                } else if model.action == .simulateRoute {
                    routePointsSection
                        .disabled(model.isRunningTask)
                        .opacity(model.isRunningTask ? 0.6 : 1.0)
                    routeModeSection
                    if model.routeStartModel.coordinate != nil && model.routeEndModel.coordinate != nil {
                        routePreviewSection
                    }
                }

                Section(header: Text("Schedule")) {
                    Picker("Repeat", selection: $model.repeatRule) {
                        ForEach(ScheduleRepeatRule.allCases) { rule in
                            Text(rule.localizedTitle).tag(rule)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(model.isRunningTask)

                    if model.repeatRule == .once {
                        if model.isRunningTask || model.task != nil {
                            DatePicker(
                                "Date & Time",
                                selection: $model.oneOffDate,
                                displayedComponents: [.date, .hourAndMinute]
                            )
                            .disabled(model.isRunningTask)
                        } else {
                            DatePicker(
                                "Date & Time",
                                selection: $model.oneOffDate,
                                in: Date()...,
                                displayedComponents: [.date, .hourAndMinute]
                            )
                        }
                    } else {
                        DatePicker(
                            "Time",
                            selection: $model.time,
                            displayedComponents: .hourAndMinute
                        )
                        .disabled(model.isRunningTask)
                    }

                    if model.repeatRule == .weekly {
                        weekdaySelector
                            .disabled(model.isRunningTask)
                            .opacity(model.isRunningTask ? 0.6 : 1.0)
                    }

                    if model.action == .simulateRoute {
                        Toggle("Stop Simulation on Arrival", isOn: $model.stopOnArrival)
                        Text(model.stopOnArrival
                             ? "Stops simulated location automatically once the route finishes."
                             : "Keeps the simulated location at the destination after arrival.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    if model.action == .setLocation || model.action == .simulateRoute {
                        HStack {
                            Text("Altitude (m)")
                            Spacer()
                            TextField("0", text: $model.altitudeText)
                                .keyboardType(.numbersAndPunctuation)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 100)
                                .disabled(model.isRunningTask)
                        }
                        .opacity(model.isRunningTask ? 0.6 : 1.0)
                    }
                }

                if !model.liveConflicts.isEmpty {
                    conflictWarningSection
                }

                Section(footer: Text("The daemon applies the task even when Andromeda is closed. One-off tasks expire after they fire; use the toggle to pause a task.")) {
                    EmptyView()
                }
            }
            .navigationTitle(model.task == nil ? "New Schedule" : "Edit Schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                }
            }
            .confirmationDialog(
                String(localized: "Schedule Conflict"),
                isPresented: $model.showSaveConflictDialog,
                titleVisibility: .visible
            ) {
                if let candidate = model.pendingSaveCandidate {
                    if let suggested = model.pendingSaveSuggestedStart {
                        Button(conflictSaveDelayLabel(for: candidate, suggested: suggested)) {
                            var adjusted = candidate
                            adjusted.hour = suggested.hour
                            adjusted.minute = suggested.minute
                            if adjusted.repeatRule == .once, let nextDate = suggested.oneOffDate {
                                adjusted.oneOffDate = nextDate
                            }
                            commitSave(adjusted, disablingIDs: [])
                        }
                    }

                    Button(String(localized: "Disable Conflicting & Save"), role: .destructive) {
                        if let runningConflict = model.pendingSaveConflicts.first(where: {
                            ScheduledLocationManager.shared.isTaskRunning($0.conflictingTask.id)
                        }) {
                            model.pendingSaveCandidate = nil
                            model.pendingSaveConflicts = []
                            model.pendingSaveSuggestedStart = nil
                            UIApplication.shared.alert(
                                title: String(localized: "Task Running"),
                                body: String(
                                    format: String(localized: "\"%@\" is currently running. Please manually stop it first before disabling it."),
                                    runningConflict.conflictingTask.name
                                )
                            )
                            return
                        }
                        let ids = model.pendingSaveConflicts.map { $0.conflictingTask.id }
                        commitSave(candidate, disablingIDs: ids)
                    }
                }

                Button("Modify Time", role: .cancel) {
                    model.pendingSaveCandidate = nil
                    model.pendingSaveConflicts = []
                    model.pendingSaveSuggestedStart = nil
                }
            } message: {
                Text(conflictDialogMessage(for: model.pendingSaveConflicts))
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .singleFavorite:
                FavoriteLocationPickerSheet(
                    title: String(localized: "Favorites"),
                    accentColor: .blue
                ) { item in
                    model.setCoordinate(CLLocationCoordinate2D(latitude: item.lat, longitude: item.long))
                    if model.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        model.name = item.name
                    }
                }
            case .routeStartFavorite:
                FavoriteLocationPickerSheet(
                    title: String(localized: "Select Start Point"),
                    accentColor: .green
                ) { item in
                    model.routeStartModel.select(
                        coordinate: CLLocationCoordinate2D(latitude: item.lat, longitude: item.long),
                        name: item.name
                    )
                }
            case .routeEndFavorite:
                FavoriteLocationPickerSheet(
                    title: String(localized: "Select Destination"),
                    accentColor: .red
                ) { item in
                    model.routeEndModel.select(
                        coordinate: CLLocationCoordinate2D(latitude: item.lat, longitude: item.long),
                        name: item.name
                    )
                }
            }
        }
        .onChange(of: model.routeStartModel.selectionVersion) { _ in
            model.handleRouteEndpointSelection()
        }
        .onChange(of: model.routeEndModel.selectionVersion) { _ in
            model.handleRouteEndpointSelection()
        }
    }

    // MARK: - Single location section

    @ViewBuilder
    private var locationSection: some View {
        Section(header: Text("Location")) {
            Picker("Source", selection: $model.locationMode) {
                ForEach(LocationMode.allCases) { mode in
                    Text(mode.localizedTitle).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            switch model.locationMode {
            case .search:
                HStack {
                    TextField("Search address...", text: $model.searchText, onCommit: { model.performSearch() })
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    if model.isSearching {
                        ProgressView()
                            .scaleEffect(0.8)
                    } else {
                        Button {
                            model.performSearch()
                        } label: {
                            Image(systemName: "magnifyingglass")
                        }
                        .buttonStyle(.borderless)
                    }
                }

                ForEach(model.searchResults, id: \.self) { item in
                    Button {
                        model.selectSearchResult(item)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name ?? String(localized: "Unknown"))
                                .font(.subheadline)
                                .foregroundColor(.primary)
                            if let address = item.placemark.title {
                                Text(address)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }

            case .manual:
                HStack {
                    TextField("Latitude", text: $model.manualLat)
                        .keyboardType(.numbersAndPunctuation)
                    Divider()
                    TextField("Longitude", text: $model.manualLon)
                        .keyboardType(.numbersAndPunctuation)
                }
                Picker("Coordinate System", selection: $model.manualCRS) {
                    ForEach(CoordinateSystem.allCases) { system in
                        Text(system.shortName).tag(system)
                    }
                }
                Button {
                    model.applyManualCoordinate()
                } label: {
                    Label("Apply Coordinates", systemImage: "arrow.down.circle")
                }

            case .current:
                Button {
                    model.applyCurrentCoordinate()
                } label: {
                    Label("Use Current Simulated Location", systemImage: "location.fill")
                }
                .disabled(!model.hasActiveLocation)
                if !model.hasActiveLocation {
                    Text("No simulated location is active right now.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Button {
                activeSheet = .singleFavorite
            } label: {
                Label("Pick from Favorites", systemImage: "star.fill")
            }

            HStack {
                Text("Selected")
                Spacer()
                if model.hasCoordinate {
                    Text(String(format: "%.6f, %.6f", model.latitude, model.longitude))
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(.secondary)
                } else {
                    Text("None")
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }
        }
    }

    // MARK: - Route points section

    @ViewBuilder
    private var routePointsSection: some View {
        Section(header: Text("Route Points")) {
            PlacePicker(
                title: String(localized: "Start Point"),
                icon: "play.circle.fill",
                tint: .green,
                defaultName: String(localized: "Start"),
                model: model.routeStartModel,
                onPickFavorite: { activeSheet = .routeStartFavorite }
            )

            HStack {
                Spacer()
                Button {
                    model.swapRouteEndpoints()
                } label: {
                    Label("Swap Start & Destination", systemImage: "arrow.up.arrow.down")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .disabled(model.routeStartModel.coordinate == nil && model.routeEndModel.coordinate == nil)
                Spacer()
            }

            PlacePicker(
                title: String(localized: "Destination"),
                icon: "flag.checkered.circle.fill",
                tint: .red,
                defaultName: String(localized: "Destination"),
                model: model.routeEndModel,
                onPickFavorite: { activeSheet = .routeEndFavorite }
            )
        }
    }

    // MARK: - Travel mode & speed section

    @ViewBuilder
    private var routeModeSection: some View {
        Section(header: Text("Travel Mode")) {
            HStack(spacing: 10) {
                ForEach(TravelMode.allCases, id: \.self) { mode in
                    Button {
                        guard model.routeTravelMode != mode else { return }
                        model.routeTravelMode = mode
                        model.updateDurationForCurrentSpeed()
                        if model.routeStartModel.coordinate != nil && model.routeEndModel.coordinate != nil {
                            model.calculateRoutes()
                        }
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: mode.icon)
                                .font(.title3)
                            Text(mode.localizedName)
                                .font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(model.routeTravelMode == mode
                                      ? Color.accentColor.opacity(0.18)
                                      : Color(UIColor.tertiarySystemFill))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(model.routeTravelMode == mode ? Color.accentColor : Color.clear, lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.borderless)
                    .foregroundColor(model.routeTravelMode == mode ? .accentColor : .primary)
                }
            }
            .padding(.vertical, 2)
            .disabled(model.isRunningTask)
            .opacity(model.isRunningTask ? 0.6 : 1.0)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Speed")
                    Spacer()
                    Text("\(String(format: "%.1f", model.routeSpeedMultiplier))x (\(model.routeTravelMode.formattedSpeed(multiplier: model.routeSpeedMultiplier)))")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                Slider(value: $model.routeSpeedMultiplier, in: 0.1...10.0, step: 0.1)
                    .onChange(of: model.routeSpeedMultiplier) { _ in
                        model.updateDurationForCurrentSpeed()
                    }
            }
        }
    }

    // MARK: - Route preview & ETA section

    @ViewBuilder
    private var routePreviewSection: some View {
        Section(header: Text("Route Preview")) {
            if model.isCalculatingRoute {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Calculating route…")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            } else if let error = model.routeErrorMessage {
                VStack(alignment: .leading, spacing: 8) {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                    Button {
                        model.calculateRoutes()
                    } label: {
                        Label("Retry", systemImage: "arrow.clockwise")
                    }
                }
            } else if model.routeCoordinates.count >= 2 {
                let effectiveSpeed = SpeedModel.effectiveSpeed(mode: model.routeTravelMode, speedMultiplier: model.routeSpeedMultiplier)
                let previewDuration = max(model.routeDuration > 0 ? model.routeDuration : (model.routeDistance / effectiveSpeed), 1.0)
                let draft = model.liveDraftTask

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Distance")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(ScheduledLocation.formatDistance(model.routeDistance))
                                .font(.subheadline.weight(.semibold))
                        }
                        Spacer()
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Estimated Duration")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(ScheduledLocation.formatDuration(previewDuration))
                                .font(.subheadline.weight(.semibold))
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Arrival Time")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(draft.arrivalTimeText() ?? draft.timeText)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.accentColor)
                        }
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.caption)
                            .foregroundColor(.accentColor)
                        Text(draft.timeRangeText)
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                        Spacer()
                        if !model.isRunningTask {
                            Button {
                                model.calculateRoutes()
                            } label: {
                                Label("Recalculate", systemImage: "arrow.clockwise")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                .padding(.vertical, 2)

                if model.calculatedRoutes.count > 1 {
                    ForEach(model.calculatedRoutes) { option in
                        let optionDuration = max(option.route.distance / effectiveSpeed, 1.0)
                        Button {
                            model.selectCalculatedRoute(at: option.index)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundColor(.primary)
                                    Text("\(ScheduledLocation.formatDistance(option.route.distance)) · \(ScheduledLocation.formatDuration(optionDuration))")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if model.selectedRouteIndex == option.index {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.accentColor)
                                }
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                }
            } else {
                Button {
                    model.calculateRoutes()
                } label: {
                    Label("Calculate Route", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill")
                }
            }
        }
    }

    // MARK: - Conflict warning section

    @ViewBuilder
    private var conflictWarningSection: some View {
        Section(header: Label("Time Conflict Detected", systemImage: "exclamationmark.triangle.fill").foregroundColor(.orange)) {
            ForEach(model.liveConflicts) { conflict in
                VStack(alignment: .leading, spacing: 2) {
                    Text(conflict.conflictingTask.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.orange)
                    Text(conflict.conflictingTask.repeatDescription)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            if let suggested = model.liveSuggestedStart {
                let suggestedText: String = {
                    if model.repeatRule == .once, let date = suggested.oneOffDate {
                        return ScheduledLocation.dateTimeFormatter.string(from: date)
                    }
                    return String(format: "%02d:%02d", suggested.hour, suggested.minute)
                }()
                Text(String(format: String(localized: "Suggested available time: %@"), suggestedText))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var weekdaySelector: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Weekdays")
                .font(.caption)
                .foregroundColor(.secondary)
            HStack(spacing: 6) {
                ForEach(1...7, id: \.self) { weekday in
                    let symbols = Calendar.current.shortWeekdaySymbols
                    let title = weekday <= symbols.count ? symbols[weekday - 1] : "\(weekday)"
                    Button {
                        if model.weekdays.contains(weekday) {
                            model.weekdays.remove(weekday)
                        } else {
                            model.weekdays.insert(weekday)
                        }
                    } label: {
                        Text(title)
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(model.weekdays.contains(weekday) ? Color.accentColor : Color(UIColor.tertiarySystemFill))
                            )
                            .foregroundColor(model.weekdays.contains(weekday) ? .white : .primary)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Save

    private func save() {
        let noticeTitle = String(localized: "Notice")
        if model.action == .setLocation && !model.hasCoordinate {
            UIApplication.shared.alert(title: noticeTitle, body: String(localized: "Please select a location first."))
            return
        }
        if model.action == .simulateRoute {
            if model.isCalculatingRoute {
                UIApplication.shared.alert(title: noticeTitle, body: String(localized: "Please wait for route calculation to finish."))
                return
            }
            guard model.routeStartModel.coordinate != nil, model.routeEndModel.coordinate != nil else {
                UIApplication.shared.alert(title: noticeTitle, body: String(localized: "Please select both a start point and a destination."))
                return
            }
            guard model.routeCoordinates.count >= 2 else {
                UIApplication.shared.alert(title: noticeTitle, body: String(localized: "Please calculate a valid route before saving."))
                return
            }
        }
        if model.repeatRule == .weekly && model.weekdays.isEmpty {
            UIApplication.shared.alert(title: noticeTitle, body: String(localized: "Select at least one weekday."))
            return
        }
        if !model.isRunningTask && model.repeatRule == .once && model.oneOffDate <= Date() {
            UIApplication.shared.alert(title: noticeTitle, body: String(localized: "Please choose a future date and time."))
            return
        }

        let updated = model.buildDraftTask(isEnabledOverride: model.task?.isEnabled ?? true)
        if updated.isEnabled && !model.isRunningTask {
            let conflicts = ScheduleConflictDetector.conflicts(for: updated, against: model.existingTasks)
            if !conflicts.isEmpty {
                model.pendingSaveCandidate = updated
                model.pendingSaveConflicts = conflicts
                model.pendingSaveSuggestedStart = ScheduleConflictDetector.suggestedNextStart(
                    for: updated,
                    against: model.existingTasks
                )
                model.showSaveConflictDialog = true
                return
            }
        }

        commitSave(updated, disablingIDs: [])
    }

    private func commitSave(_ updated: ScheduledLocation, disablingIDs: [UUID]) {
        let coordsToPersist: [CLLocationCoordinate2D]? = updated.action == .simulateRoute ? model.routeCoordinates : nil
        onSave(updated, coordsToPersist, disablingIDs)
        dismiss()
    }
}
