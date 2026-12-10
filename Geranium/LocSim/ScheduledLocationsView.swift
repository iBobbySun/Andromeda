//
//  ScheduledLocationsView.swift
//  Andromeda
//
//  Manage location tasks executed by the launchd daemon.
//

import SwiftUI
import MapKit
import CoreLocation

struct ScheduledLocationsView: View {
    @Binding var isPresented: Bool
    var currentLat: Double
    var currentLong: Double
    var hasActiveLocation: Bool
    var currentAltitude: Double = 0

    @ObservedObject private var manager = ScheduledLocationManager.shared

    @State private var showAddSheet = false
    @State private var editingTask: ScheduledLocation?

    var body: some View {
        NavigationView {
            List {
                statusSection

                if manager.tasks.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("No Scheduled Tasks")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                            Text("Add a task and the LaunchDaemon will be installed automatically. Tasks keep firing after the app is swiped away.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                } else {
                    Section(header: Text("Scheduled Tasks")) {
                        ForEach(manager.tasks) { task in
                            taskRow(task)
                        }
                    }
                }

                if let status = manager.daemonStatus,
                   status.lastResult != nil || status.lastRunAt != nil {
                    Section(header: Text("Last Run")) {
                        if let result = status.lastResult {
                            Text(result)
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                        if let lastRun = status.lastRunAt {
                            HStack {
                                Text("Time")
                                    .font(.caption)
                                Spacer()
                                Text(ScheduledLocation.dateTimeFormatter.string(from: lastRun))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                Section(header: Text("Diagnostics")) {
                    Button {
                        UIPasteboard.general.string = manager.diagnosticTail
                    } label: {
                        Label("Copy Daemon Log", systemImage: "doc.on.doc")
                    }
                    Button {
                        manager.refreshDiagnostics()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    Text(manager.diagnosticTail)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.secondary)
                        .lineLimit(14)
                }

                Section(footer: Text("Tasks are fired by the system launchd daemon, so they keep running after the app is swiped away. The device must stay jailbroken; after a reboot, re-activate the jailbreak to resume schedules. The daemon log is also exported to Documents/AndromedaDiagnostics for USB retrieval.")) {
                    EmptyView()
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Scheduled Location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { isPresented = false }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            ScheduledLocationEditor(
                task: nil,
                currentLat: currentLat,
                currentLong: currentLong,
                hasActiveLocation: hasActiveLocation,
                currentAltitude: currentAltitude,
                onSave: { manager.upsert($0) }
            )
        }
        .sheet(item: $editingTask) { task in
            ScheduledLocationEditor(
                task: task,
                currentLat: currentLat,
                currentLong: currentLong,
                hasActiveLocation: hasActiveLocation,
                currentAltitude: currentAltitude,
                onSave: { manager.upsert($0) }
            )
        }
    }

    // MARK: - Status

    private var statusTitle: String {
        if manager.isSyncing {
            return String(localized: "Syncing daemon…")
        }
        if manager.isDaemonReady {
            return String(localized: "Daemon ready")
        }
        if manager.enabledTaskCount == 0 {
            return String(localized: "No enabled tasks")
        }
        return String(localized: "Daemon not installed")
    }

    private var statusColor: Color {
        if manager.isSyncing { return .orange }
        if manager.isDaemonReady { return .green }
        if manager.enabledTaskCount == 0 { return .secondary }
        return .red
    }

    @ViewBuilder
    private var statusSection: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: manager.isDaemonReady ? "checkmark.shield.fill" : "shield.slash.fill")
                    .font(.title3)
                    .foregroundColor(statusColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(statusTitle)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    if !manager.lastSyncMessage.isEmpty {
                        Text(manager.lastSyncMessage)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                Spacer()

                if manager.isSyncing {
                    ProgressView()
                } else {
                    Button {
                        manager.syncDaemon()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                }
            }

            if let testTask = manager.tasks.first(where: { $0.isEnabled && $0.action == .setLocation }) {
                Button {
                    let code = RootHelper.setSimulatedLocationFromDaemon(
                        latitude: testTask.latitude,
                        longitude: testTask.longitude,
                        altitude: testTask.altitude
                    )
                    if code == 0 {
                        UIApplication.shared.alert(
                            title: String(localized: "Daemon test started"),
                            body: String(
                                format: String(localized: "The root helper set the simulated location to %@. If the location does not change, check daemon.log in /var/mobile/Library/Andromeda."),
                                testTask.name
                            )
                        )
                    } else {
                        UIApplication.shared.alert(
                            title: String(localized: "Daemon test failed"),
                            body: String(
                                format: String(localized: "Root helper exited with code %d. See daemon.log in /var/mobile/Library/Andromeda."),
                                code
                            )
                        )
                    }
                } label: {
                    Label("Test Daemon Now", systemImage: "bolt.horizontal.circle")
                }
            }
        }
    }

    // MARK: - Rows

    private func taskRow(_ task: ScheduledLocation) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(task.name)
                    .font(.headline)

                HStack(spacing: 6) {
                    Image(systemName: task.action == .setLocation ? "mappin.circle.fill" : "location.slash.fill")
                        .foregroundColor(task.action == .setLocation ? .blue : .red)
                        .font(.caption)
                    Text(task.action == .setLocation
                         ? task.coordinateText
                         : String(localized: "Stops location simulation"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .foregroundColor(.orange)
                        .font(.caption)
                    Text(task.repeatDescription)
                        .font(.caption)
                    if let next = task.nextFireDate() {
                        Text("·")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text(String(
                            format: String(localized: "Next: %@"),
                            ScheduledLocation.dateTimeFormatter.string(from: next)
                        ))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { editingTask = task }

            Spacer()

            Toggle("", isOn: Binding(
                get: { task.isEnabled },
                set: { manager.setEnabled(id: task.id, enabled: $0) }
            ))
            .labelsHidden()
        }
        .padding(.vertical, 2)
        .opacity(task.isEnabled ? 1 : 0.55)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                manager.delete(id: task.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            Button {
                editingTask = task
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            .tint(.blue)
        }
        .contextMenu {
            Button {
                editingTask = task
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            Button(role: .destructive) {
                manager.delete(id: task.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

// MARK: - Editor

struct ScheduledLocationEditor: View {
    enum LocationMode: String, CaseIterable, Identifiable {
        case search
        case manual
        case current

        var id: String { rawValue }

        var localizedTitle: String {
            switch self {
            case .search: return String(localized: "Search")
            case .manual: return String(localized: "Manual")
            case .current: return String(localized: "Current")
            }
        }
    }

    @Environment(\.dismiss) private var dismiss

    let task: ScheduledLocation?
    let currentLat: Double
    let currentLong: Double
    let hasActiveLocation: Bool
    let currentAltitude: Double
    let onSave: (ScheduledLocation) -> Void

    @State private var name: String
    @State private var action: ScheduledAction
    @State private var repeatRule: ScheduleRepeatRule
    @State private var time: Date
    @State private var oneOffDate: Date
    @State private var weekdays: Set<Int>
    @State private var latitude: Double
    @State private var longitude: Double
    @State private var hasCoordinate: Bool
    @State private var altitudeText: String

    @State private var locationMode: LocationMode = .search
    @State private var searchText = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var isSearching = false
    @State private var manualLat = ""
    @State private var manualLon = ""
    @State private var manualCRS: CoordinateSystem = .wgs84
    @State private var showFavoritesPicker = false

    init(
        task: ScheduledLocation?,
        currentLat: Double,
        currentLong: Double,
        hasActiveLocation: Bool,
        currentAltitude: Double,
        onSave: @escaping (ScheduledLocation) -> Void
    ) {
        self.task = task
        self.currentLat = currentLat
        self.currentLong = currentLong
        self.hasActiveLocation = hasActiveLocation
        self.currentAltitude = currentAltitude
        self.onSave = onSave

        let calendar = Calendar.current
        let defaultTime = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: Date()) ?? Date()

        _name = State(initialValue: task?.name ?? "")
        _action = State(initialValue: task?.action ?? .setLocation)
        _repeatRule = State(initialValue: task?.repeatRule ?? .daily)
        _time = State(initialValue: task.map {
            calendar.date(bySettingHour: $0.hour, minute: $0.minute, second: 0, of: Date()) ?? defaultTime
        } ?? defaultTime)
        _oneOffDate = State(initialValue: task?.oneOffDate ?? Date().addingTimeInterval(3600))
        _weekdays = State(initialValue: Set(task?.weekdays ?? [2, 3, 4, 5, 6]))
        _latitude = State(initialValue: task?.latitude ?? (hasActiveLocation ? currentLat : 0))
        _longitude = State(initialValue: task?.longitude ?? (hasActiveLocation ? currentLong : 0))
        _hasCoordinate = State(initialValue: task != nil ? task?.action == .setLocation : hasActiveLocation)
        _altitudeText = State(initialValue: String(format: "%.0f", task?.altitude ?? (hasActiveLocation ? currentAltitude : 0)))
        _manualLat = State(initialValue: task != nil ? String(format: "%.6f", task?.latitude ?? 0) : "")
        _manualLon = State(initialValue: task != nil ? String(format: "%.6f", task?.longitude ?? 0) : "")
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Task")) {
                    TextField("Name (e.g. Office)", text: $name)
                    Picker("Action", selection: $action) {
                        ForEach(ScheduledAction.allCases) { item in
                            Text(item.localizedTitle).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if action == .setLocation {
                    locationSection
                }

                Section(header: Text("Schedule")) {
                    Picker("Repeat", selection: $repeatRule) {
                        ForEach(ScheduleRepeatRule.allCases) { rule in
                            Text(rule.localizedTitle).tag(rule)
                        }
                    }
                    .pickerStyle(.segmented)

                    if repeatRule == .once {
                        DatePicker(
                            "Date & Time",
                            selection: $oneOffDate,
                            in: Date()...,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                    } else {
                        DatePicker(
                            "Time",
                            selection: $time,
                            displayedComponents: .hourAndMinute
                        )
                    }

                    if repeatRule == .weekly {
                        weekdaySelector
                    }

                    if action == .setLocation {
                        HStack {
                            Text("Altitude (m)")
                            Spacer()
                            TextField("0", text: $altitudeText)
                                .keyboardType(.numbersAndPunctuation)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 100)
                        }
                    }
                }

                Section(footer: Text("The daemon applies the task even when Andromeda is closed. One-off tasks expire after they fire; use the toggle to pause a task.")) {
                    EmptyView()
                }
            }
            .navigationTitle(task == nil ? "New Schedule" : "Edit Schedule")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                }
            }
        }
        .sheet(isPresented: $showFavoritesPicker) {
            FavoriteLocationPicker { entry in
                setCoordinate(CLLocationCoordinate2D(latitude: entry.lat, longitude: entry.lon))
                if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    name = entry.name
                }
                showFavoritesPicker = false
            }
        }
    }

    // MARK: Location section

    @ViewBuilder
    private var locationSection: some View {
        Section(header: Text("Location")) {
            Picker("Source", selection: $locationMode) {
                ForEach(LocationMode.allCases) { mode in
                    Text(mode.localizedTitle).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            switch locationMode {
            case .search:
                HStack {
                    TextField("Search address...", text: $searchText, onCommit: { performSearch() })
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    if isSearching {
                        ProgressView()
                            .scaleEffect(0.8)
                    } else {
                        Button {
                            performSearch()
                        } label: {
                            Image(systemName: "magnifyingglass")
                        }
                        .buttonStyle(.borderless)
                    }
                }

                ForEach(searchResults, id: \.self) { item in
                    Button {
                        selectSearchResult(item)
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
                    TextField("Latitude", text: $manualLat)
                        .keyboardType(.numbersAndPunctuation)
                    Divider()
                    TextField("Longitude", text: $manualLon)
                        .keyboardType(.numbersAndPunctuation)
                }
                Picker("Coordinate System", selection: $manualCRS) {
                    ForEach(CoordinateSystem.allCases) { system in
                        Text(system.shortName).tag(system)
                    }
                }
                Button {
                    applyManualCoordinate()
                } label: {
                    Label("Apply Coordinates", systemImage: "arrow.down.circle")
                }

            case .current:
                Button {
                    applyCurrentCoordinate()
                } label: {
                    Label("Use Current Simulated Location", systemImage: "location.fill")
                }
                .disabled(!hasActiveLocation)
                if !hasActiveLocation {
                    Text("No simulated location is active right now.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Button {
                showFavoritesPicker = true
            } label: {
                Label("Pick from Favorites", systemImage: "star.fill")
            }

            HStack {
                Text("Selected")
                Spacer()
                if hasCoordinate {
                    Text(String(format: "%.6f, %.6f", latitude, longitude))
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
                        if weekdays.contains(weekday) {
                            weekdays.remove(weekday)
                        } else {
                            weekdays.insert(weekday)
                        }
                    } label: {
                        Text(title)
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(weekdays.contains(weekday) ? Color.accentColor : Color(UIColor.tertiarySystemFill))
                            )
                            .foregroundColor(weekdays.contains(weekday) ? .white : .primary)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: Actions

    private func performSearch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        isSearching = true
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        MKLocalSearch(request: request).start { response, _ in
            DispatchQueue.main.async {
                isSearching = false
                searchResults = response?.mapItems ?? []
                if searchResults.isEmpty {
                    UIApplication.shared.alert(body: String(
                        format: String(localized: "No results found for '%@'"),
                        query
                    ))
                }
            }
        }
    }

    private func selectSearchResult(_ item: MKMapItem) {
        let wgs = CoordTransform.mapToWgs84(item.placemark.coordinate)
        setCoordinate(wgs)
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let placeName = item.name {
            name = placeName
        }
        searchResults = []
        searchText = ""
    }

    private func applyManualCoordinate() {
        guard let lat = Double(manualLat.trimmingCharacters(in: .whitespaces)),
              let lon = Double(manualLon.trimmingCharacters(in: .whitespaces)),
              (-90...90).contains(lat),
              (-180...180).contains(lon) else {
            UIApplication.shared.alert(body: String(localized: "Enter a valid latitude and longitude."))
            return
        }
        let converted = CoordTransform.toWgs84(
            CLLocationCoordinate2D(latitude: lat, longitude: lon),
            from: manualCRS
        )
        setCoordinate(converted)
    }

    private func applyCurrentCoordinate() {
        guard hasActiveLocation else {
            UIApplication.shared.alert(body: String(localized: "No simulated location is active right now."))
            return
        }
        setCoordinate(CLLocationCoordinate2D(latitude: currentLat, longitude: currentLong))
    }

    private func setCoordinate(_ coordinate: CLLocationCoordinate2D) {
        latitude = coordinate.latitude
        longitude = coordinate.longitude
        hasCoordinate = true
        manualLat = String(format: "%.6f", coordinate.latitude)
        manualLon = String(format: "%.6f", coordinate.longitude)
    }

    private func save() {
        if action == .setLocation && !hasCoordinate {
            UIApplication.shared.alert(body: String(localized: "Please select a location first."))
            return
        }
        if repeatRule == .weekly && weekdays.isEmpty {
            UIApplication.shared.alert(body: String(localized: "Select at least one weekday."))
            return
        }
        if repeatRule == .once && oneOffDate <= Date() {
            UIApplication.shared.alert(body: String(localized: "Please choose a future date and time."))
            return
        }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = task ?? ScheduledLocation(name: "")
        updated.name = trimmedName.isEmpty
            ? (action == .setLocation ? String(localized: "Scheduled Location") : String(localized: "Stop Simulation"))
            : trimmedName
        updated.action = action
        if action == .setLocation {
            updated.latitude = latitude
            updated.longitude = longitude
            updated.altitude = Double(altitudeText) ?? 0
        }
        updated.repeatRule = repeatRule

        let calendar = Calendar.current
        let components = calendar.dateComponents([.hour, .minute], from: time)
        updated.hour = components.hour ?? 8
        updated.minute = components.minute ?? 0
        updated.weekdays = Array(weekdays).sorted()

        if repeatRule == .once {
            let oneOffComponents = calendar.dateComponents([.hour, .minute], from: oneOffDate)
            updated.hour = oneOffComponents.hour ?? updated.hour
            updated.minute = oneOffComponents.minute ?? updated.minute
            updated.oneOffDate = oneOffDate
        } else {
            updated.oneOffDate = nil
        }

        onSave(updated)
        dismiss()
    }
}

// MARK: - Favorites picker

private struct FavoriteEntry: Identifiable {
    let id: Int
    let name: String
    let lat: Double
    let lon: Double
}

private struct FavoriteLocationPicker: View {
    @Environment(\.dismiss) private var dismiss
    let onSelect: (FavoriteEntry) -> Void

    private let entries: [FavoriteEntry]

    init(onSelect: @escaping (FavoriteEntry) -> Void) {
        self.onSelect = onSelect
        self.entries = BookMarkRetrieve().enumerated().compactMap { index, bookmark in
            guard let name = bookmark["name"] as? String,
                  let lat = (bookmark["lat"] as? NSNumber)?.doubleValue,
                  let lon = (bookmark["long"] as? NSNumber)?.doubleValue else { return nil }
            return FavoriteEntry(id: index, name: name, lat: lat, lon: lon)
        }
    }

    var body: some View {
        NavigationView {
            List {
                if entries.isEmpty {
                    Text("No Favorites Yet")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(entries) { entry in
                        Button {
                            onSelect(entry)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.name)
                                    .foregroundColor(.primary)
                                Text(String(format: "%.5f, %.5f", entry.lat, entry.lon))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Favorites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
