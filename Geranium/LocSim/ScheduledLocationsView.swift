//
//  ScheduledLocationsView.swift
//  Andromeda
//
//  Manage scheduled location and scheduled route tasks executed by the launchd daemon.
//

import SwiftUI
import MapKit
import CoreLocation
import Combine
import AndromedaCore

struct ScheduledLocationsView: View {
    @Binding var isPresented: Bool
    var currentLat: Double
    var currentLong: Double
    var hasActiveLocation: Bool
    var currentAltitude: Double = 0
    var onShowRouteOnMap: ((ScheduledLocation) -> Void)? = nil
    var onFocusActiveRoute: (() -> Void)? = nil

    @ObservedObject private var manager = ScheduledLocationManager.shared

    private enum ActiveSheet: Identifiable {
        case add
        case edit(ScheduledLocation)
        case batchImport

        var id: String {
            switch self {
            case .add: return "add"
            case .edit(let task): return "edit-\(task.id.uuidString)"
            case .batchImport: return "batchImport"
            }
        }
    }

    @State private var activeSheet: ActiveSheet?

    // Conflict prompt when toggling a paused task back on.
    @State private var pendingToggleTask: ScheduledLocation?
    @State private var pendingToggleConflicts: [ScheduleConflict] = []
    @State private var pendingToggleSuggestedStart: (hour: Int, minute: Int, oneOffDate: Date?)?
    @State private var showToggleConflictDialog = false

    // Live speed slider state for the currently executing daemon route.
    @State private var activeSpeedDraft: Double = 1.0
    @State private var activeSpeedTaskID: String = ""
    @State private var isDraggingActiveSpeed: Bool = false

    private let stateRefreshTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private static let heartbeatTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    var body: some View {
        NavigationView {
            List {
                statusSection

                if let activeRoute = manager.daemonStatus?.activeRoute {
                    activeRouteSection(activeRoute)
                }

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
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        activeSheet = .batchImport
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                    }
                    .accessibilityLabel("Batch Import")

                    Button {
                        activeSheet = .add
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .onReceive(stateRefreshTimer) { _ in
                manager.loadDaemonState()
            }
            .confirmationDialog(
                String(localized: "Schedule Conflict"),
                isPresented: $showToggleConflictDialog,
                titleVisibility: .visible
            ) {
                if let task = pendingToggleTask {
                    if let suggested = pendingToggleSuggestedStart {
                        let label = conflictDelayLabel(for: task, suggested: suggested)
                        Button(label) {
                            var updated = task
                            updated.hour = suggested.hour
                            updated.minute = suggested.minute
                            if updated.repeatRule == .once, let nextDate = suggested.oneOffDate {
                                updated.oneOffDate = nextDate
                            }
                            updated.isEnabled = true
                            manager.upsert(updated)
                            clearPendingToggleConflict()
                        }
                    }

                    Button(String(localized: "Disable Conflicting & Enable"), role: .destructive) {
                        if let runningConflict = pendingToggleConflicts.first(where: { manager.isTaskRunning($0.conflictingTask.id) }) {
                            clearPendingToggleConflict()
                            UIApplication.shared.alert(
                                title: String(localized: "Task Running"),
                                body: String(
                                    format: String(localized: "\"%@\" is currently running. Please manually stop it first before disabling it."),
                                    runningConflict.conflictingTask.name
                                )
                            )
                            return
                        }
                        let ids = pendingToggleConflicts.map { $0.conflictingTask.id }
                        manager.setEnabled(id: task.id, enabled: true, disablingIDs: ids)
                        clearPendingToggleConflict()
                    }
                }

                Button("Cancel", role: .cancel) {
                    clearPendingToggleConflict()
                }
            } message: {
                Text(conflictDialogMessage(for: pendingToggleConflicts))
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .add:
                ScheduledLocationEditor(
                    task: nil,
                    existingTasks: manager.tasks,
                    isRunningTask: false,
                    currentLat: currentLat,
                    currentLong: currentLong,
                    hasActiveLocation: hasActiveLocation,
                    currentAltitude: currentAltitude,
                    onSave: { updated, routeCoords, disablingIDs in
                        manager.upsert(updated, routeCoordinates: routeCoords, disablingIDs: disablingIDs)
                    }
                )
            case .edit(let task):
                ScheduledLocationEditor(
                    task: task,
                    existingTasks: manager.tasks,
                    isRunningTask: manager.isTaskRunning(task.id),
                    currentLat: currentLat,
                    currentLong: currentLong,
                    hasActiveLocation: hasActiveLocation,
                    currentAltitude: currentAltitude,
                    onSave: { updated, routeCoords, disablingIDs in
                        let wasRunning = manager.isTaskRunning(updated.id)
                        manager.upsert(updated, routeCoordinates: routeCoords, disablingIDs: disablingIDs)
                        if wasRunning {
                            manager.updateActiveDaemonRouteSettings(task: updated)
                        }
                    }
                )
            case .batchImport:
                ScheduledBatchImportView(
                    existingTasks: manager.tasks,
                    hasRunningTask: manager.daemonStatus?.activeRoute != nil,
                    runningTaskName: manager.daemonStatus?.activeRoute?.taskName,
                    onImport: { items, replaceExisting in
                        manager.batchImport(items, replaceExisting: replaceExisting)
                    }
                )
            }
        }
    }

    // MARK: - Active route banner

    @ViewBuilder
    private func activeRouteSection(_ active: ScheduledLocationManager.ActiveDaemonRoute) -> some View {
        let displayedMultiplier = (isDraggingActiveSpeed && activeSpeedTaskID == active.taskID)
            ? activeSpeedDraft
            : active.speedMultiplier
        let projectedEnd = manager.projectedEndDate(for: active, atSpeedMultiplier: displayedMultiplier)
        let overlapWarning = manager.overlappingUpcomingTask(for: active, projectedEnd: projectedEnd)

        Section(header: Text("Active Scheduled Route")) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: active.isPaused ? "pause.circle.fill" : "location.north.line.fill")
                        .foregroundColor(active.isPaused ? .orange : .green)
                    Text(active.taskName.isEmpty ? String(localized: "Scheduled Route") : active.taskName)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                    if active.isPaused {
                        Text("Paused")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.orange.opacity(0.18)))
                            .foregroundColor(.orange)
                    }
                    Spacer()
                    Text("\(Int((active.progress * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .fontWeight(.bold)
                        .foregroundColor(active.isPaused ? .orange : .green)
                }

                if !active.startName.isEmpty || !active.endName.isEmpty {
                    Text("\(active.startName) → \(active.endName)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                ProgressView(value: active.progress)
                    .progressViewStyle(LinearProgressViewStyle(tint: active.isPaused ? .orange : .green))

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Speed")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("\(String(format: "%.1f", displayedMultiplier))x (\(active.resolvedTravelMode.formattedSpeed(multiplier: displayedMultiplier)))")
                            .font(.caption.monospacedDigit().weight(.medium))
                            .foregroundColor(.primary)
                    }

                    Slider(
                        value: Binding(
                            get: {
                                if isDraggingActiveSpeed && activeSpeedTaskID == active.taskID {
                                    return activeSpeedDraft
                                }
                                return active.speedMultiplier
                            },
                            set: { newValue in
                                let rounded = (newValue * 10.0).rounded() / 10.0
                                activeSpeedTaskID = active.taskID
                                activeSpeedDraft = rounded
                                if !isDraggingActiveSpeed, let uuid = UUID(uuidString: active.taskID) {
                                    manager.updateActiveDaemonRouteSpeed(taskID: uuid, speedMultiplier: rounded)
                                }
                            }
                        ),
                        in: 0.1...10.0,
                        step: 0.1,
                        onEditingChanged: { editing in
                            isDraggingActiveSpeed = editing
                            activeSpeedTaskID = active.taskID
                            if editing {
                                activeSpeedDraft = active.speedMultiplier
                            } else if let uuid = UUID(uuidString: active.taskID) {
                                manager.updateActiveDaemonRouteSpeed(taskID: uuid, speedMultiplier: activeSpeedDraft)
                            }
                        }
                    )
                }

                if let overlap = overlapWarning {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundColor(.orange)
                        Text(String(
                            format: String(localized: "Will overlap with \"%@\" (%@); the newer task will take over when due."),
                            overlap.task.name,
                            ScheduledLocation.timeFormatter.string(from: overlap.fireDate)
                        ))
                        .font(.caption2)
                        .foregroundColor(.orange)
                    }
                }

                HStack {
                    if active.isPaused {
                        Text("Paused")
                            .font(.caption)
                            .foregroundColor(.orange)
                    } else {
                        Text(String(
                            format: String(localized: "ETA: %@"),
                            ScheduledLocation.timeFormatter.string(from: projectedEnd)
                        ))
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                    }
                    Spacer()
                    if let onFocusActiveRoute = onFocusActiveRoute {
                        Button {
                            onFocusActiveRoute()
                        } label: {
                            Label("View on Map", systemImage: "map")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.borderless)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        manager.toggleActiveDaemonRoutePause()
                    } label: {
                        Label(
                            active.isPaused ? "Resume" : "Pause",
                            systemImage: active.isPaused ? "play.fill" : "pause.fill"
                        )
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.orange)

                    Button(role: .destructive) {
                        manager.stopActiveDaemonRoute(stopSimulation: true)
                    } label: {
                        Label("Stop", systemImage: "stop.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                }
            }
            .padding(.vertical, 4)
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

            if let info = manager.daemonHeartbeatInfo {
                HStack(spacing: 8) {
                    Image(systemName: manager.daemonHeartbeatFresh ? "waveform.path.ecg" : "clock.arrow.circlepath")
                        .font(.caption)
                        .foregroundColor(manager.daemonHeartbeatFresh ? .green : .secondary)
                    Text(daemonHeartbeatSummary(info))
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private func daemonHeartbeatSummary(_ info: ScheduledLocationManager.DaemonHeartbeatInfo) -> String {
        var parts: [String] = []
        if let pid = info.pid {
            parts.append("PID \(pid)")
        }
        parts.append("v\(info.protocolVersion)")
        if let ts = info.timestamp {
            parts.append(String(
                format: String(localized: "Heartbeat %@"),
                Self.heartbeatTimeFormatter.string(from: ts)
            ))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Rows

    private func taskRow(_ task: ScheduledLocation) -> some View {
        let isRunning = manager.daemonStatus?.activeRoute?.taskID == task.id.uuidString
        let hasConflict = task.isEnabled && ScheduleConflictDetector.hasConflict(task: task, in: manager.tasks)

        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(task.name)
                        .font(.headline)

                    if isRunning {
                        let isPaused = manager.daemonStatus?.activeRoute?.isPaused == true
                        Text(isPaused ? "Paused" : "Running")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill((isPaused ? Color.orange : Color.green).opacity(0.18)))
                            .foregroundColor(isPaused ? .orange : .green)
                    }

                    if hasConflict {
                        Text("Conflict")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.orange.opacity(0.2)))
                            .foregroundColor(.orange)
                    }
                }

                switch task.action {
                case .setLocation:
                    HStack(spacing: 6) {
                        Image(systemName: "mappin.circle.fill")
                            .foregroundColor(.blue)
                            .font(.caption)
                        Text(task.coordinateText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                case .simulateRoute:
                    HStack(spacing: 6) {
                        Image(systemName: task.resolvedTravelMode.icon)
                            .foregroundColor(.indigo)
                            .font(.caption)
                        Text(task.routeSummaryText)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }

                    HStack(spacing: 6) {
                        Text("\(task.resolvedTravelMode.localizedName) \(String(format: "%.1fx", task.resolvedSpeedMultiplier))")
                        Text("·")
                        Text(task.formattedRouteDistance)
                        Text("·")
                        Text(task.formattedRouteDuration)
                        if task.stopOnArrival {
                            Text("·")
                            Text("Stop on arrival")
                        }
                    }
                    .font(.caption2)
                    .foregroundColor(.secondary)

                case .stopSimulation:
                    HStack(spacing: 6) {
                        Image(systemName: "location.slash.fill")
                            .foregroundColor(.red)
                            .font(.caption)
                        Text("Stops location simulation")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .foregroundColor(.orange)
                        .font(.caption)
                    Text(task.repeatDescription)
                        .font(.caption)
                    if task.isEnabled && task.repeatRule != .once && !isRunning,
                       let next = task.nextFireDate() {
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
            .onTapGesture { activeSheet = .edit(task) }

            Spacer()

            Toggle("", isOn: Binding(
                get: { task.isEnabled },
                set: { newValue in
                    handleToggle(task: task, enabled: newValue)
                }
            ))
            .labelsHidden()
        }
        .padding(.vertical, 2)
        .opacity(task.isEnabled ? 1 : 0.55)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                handleDelete(task: task)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            Button {
                activeSheet = .edit(task)
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            .tint(.blue)
            if task.action == .simulateRoute {
                Button {
                    if isRunning {
                        onFocusActiveRoute?()
                    } else {
                        onShowRouteOnMap?(task)
                    }
                } label: {
                    Label("Show on Map", systemImage: "map")
                }
                .tint(.teal)
            }
        }
        .contextMenu {
            if task.action == .simulateRoute {
                Button {
                    if isRunning {
                        onFocusActiveRoute?()
                    } else {
                        onShowRouteOnMap?(task)
                    }
                } label: {
                    Label("Show on Map", systemImage: "map")
                }
            }
            Button {
                activeSheet = .edit(task)
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            Button(role: .destructive) {
                handleDelete(task: task)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    // MARK: - Toggle & delete guards

    private func handleDelete(task: ScheduledLocation) {
        if manager.isTaskRunning(task.id) {
            UIApplication.shared.alert(
                title: String(localized: "Task Running"),
                body: String(localized: "This scheduled task is currently running. Please manually stop the active route first before deleting it.")
            )
            return
        }
        manager.delete(id: task.id)
    }

    private func handleToggle(task: ScheduledLocation, enabled: Bool) {
        guard enabled else {
            if manager.isTaskRunning(task.id) {
                UIApplication.shared.alert(
                    title: String(localized: "Task Running"),
                    body: String(localized: "This scheduled task is currently running. Please manually stop the active route first before turning it off.")
                )
                return
            }
            manager.setEnabled(id: task.id, enabled: false)
            return
        }
        var candidate = task
        candidate.isEnabled = true
        let conflicts = ScheduleConflictDetector.conflicts(for: candidate, against: manager.tasks)
        if conflicts.isEmpty {
            manager.setEnabled(id: task.id, enabled: true)
            return
        }
        pendingToggleTask = task
        pendingToggleConflicts = conflicts
        pendingToggleSuggestedStart = ScheduleConflictDetector.suggestedNextStart(
            for: candidate,
            against: manager.tasks
        )
        showToggleConflictDialog = true
    }

    private func clearPendingToggleConflict() {
        pendingToggleTask = nil
        pendingToggleConflicts = []
        pendingToggleSuggestedStart = nil
    }
}

// MARK: - Conflict text helpers

private func conflictDialogMessage(for conflicts: [ScheduleConflict]) -> String {
    let lines = conflicts.map { "• \($0.summary)" }.joined(separator: "\n")
    return String(
        format: String(localized: "Only one scheduled task can run at a time. Overlaps with:\n%@"),
        lines
    )
}

private func conflictDelayLabel(
    for task: ScheduledLocation,
    suggested: (hour: Int, minute: Int, oneOffDate: Date?)
) -> String {
    let timeText: String
    if task.repeatRule == .once, let date = suggested.oneOffDate {
        timeText = ScheduledLocation.dateTimeFormatter.string(from: date)
    } else {
        timeText = String(format: "%02d:%02d", suggested.hour, suggested.minute)
    }
    return String(format: String(localized: "Delay to %@ & Enable"), timeText)
}

private func conflictSaveDelayLabel(
    for task: ScheduledLocation,
    suggested: (hour: Int, minute: Int, oneOffDate: Date?)
) -> String {
    let timeText: String
    if task.repeatRule == .once, let date = suggested.oneOffDate {
        timeText = ScheduledLocation.dateTimeFormatter.string(from: date)
    } else {
        timeText = String(format: "%02d:%02d", suggested.hour, suggested.minute)
    }
    return String(format: String(localized: "Delay to %@ & Save"), timeText)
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

    private struct CalculatedRouteOption: Identifiable {
        let id = UUID()
        let index: Int
        let route: MKRoute
        let wgsCoordinates: [CLLocationCoordinate2D]

        var name: String {
            if index == 0 { return String(localized: "Fastest Route") }
            return String(format: String(localized: "Alternative %lld"), index)
        }
    }

    @Environment(\.dismiss) private var dismiss

    let task: ScheduledLocation?
    let existingTasks: [ScheduledLocation]
    let isRunningTask: Bool
    let currentLat: Double
    let currentLong: Double
    let hasActiveLocation: Bool
    let currentAltitude: Double
    let onSave: (ScheduledLocation, [CLLocationCoordinate2D]?, [UUID]) -> Void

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

    // Single-point location state
    @State private var locationMode: LocationMode = .search
    @State private var searchText = ""
    @State private var searchResults: [MKMapItem] = []
    @State private var isSearching = false
    @State private var manualLat = ""
    @State private var manualLon = ""
    @State private var manualCRS: CoordinateSystem = .wgs84

    // Scheduled route state (stored strictly in WGS-84)
    @State private var routeStartName: String
    @State private var routeStartCoord: CLLocationCoordinate2D?
    @State private var routeStartQuery = ""
    @State private var routeStartResults: [MKMapItem] = []
    @State private var isSearchingRouteStart = false
    @State private var showStartManual = false
    @State private var startManualLat = ""
    @State private var startManualLon = ""
    @State private var startManualCRS: CoordinateSystem = .wgs84

    @State private var routeEndName: String
    @State private var routeEndCoord: CLLocationCoordinate2D?
    @State private var routeEndQuery = ""
    @State private var routeEndResults: [MKMapItem] = []
    @State private var isSearchingRouteEnd = false
    @State private var showEndManual = false
    @State private var endManualLat = ""
    @State private var endManualLon = ""
    @State private var endManualCRS: CoordinateSystem = .wgs84

    @State private var routeTravelMode: TravelMode
    @State private var routeSpeedMultiplier: Double
    @State private var routeDistance: Double
    @State private var routeDuration: TimeInterval
    @State private var routeCoordinates: [CLLocationCoordinate2D]
    @State private var stopOnArrival: Bool

    @State private var calculatedRoutes: [CalculatedRouteOption] = []
    @State private var selectedRouteIndex: Int = 0
    @State private var isCalculatingRoute = false
    @State private var routeErrorMessage: String? = nil
    @State private var routeRequestToken: Int = 0

    // Consolidated modal sheet state (avoids multi-.sheet conflicts on iOS 15/16)
    @State private var activeSheet: EditorSheet? = nil

    // Save conflict resolution
    @State private var pendingSaveCandidate: ScheduledLocation? = nil
    @State private var pendingSaveConflicts: [ScheduleConflict] = []
    @State private var pendingSaveSuggestedStart: (hour: Int, minute: Int, oneOffDate: Date?)? = nil
    @State private var showSaveConflictDialog = false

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
        self.task = task
        self.existingTasks = existingTasks
        self.isRunningTask = isRunningTask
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

        let initialStartCoord: CLLocationCoordinate2D?
        if let sLat = task?.routeStartLat, let sLon = task?.routeStartLon {
            initialStartCoord = CLLocationCoordinate2D(latitude: sLat, longitude: sLon)
        } else {
            initialStartCoord = nil
        }
        let initialEndCoord: CLLocationCoordinate2D?
        if let eLat = task?.routeEndLat, let eLon = task?.routeEndLon {
            initialEndCoord = CLLocationCoordinate2D(latitude: eLat, longitude: eLon)
        } else {
            initialEndCoord = nil
        }

        _routeStartName = State(initialValue: task?.routeStartName ?? "")
        _routeStartCoord = State(initialValue: initialStartCoord)
        _startManualLat = State(initialValue: initialStartCoord.map { String(format: "%.6f", $0.latitude) } ?? "")
        _startManualLon = State(initialValue: initialStartCoord.map { String(format: "%.6f", $0.longitude) } ?? "")

        _routeEndName = State(initialValue: task?.routeEndName ?? "")
        _routeEndCoord = State(initialValue: initialEndCoord)
        _endManualLat = State(initialValue: initialEndCoord.map { String(format: "%.6f", $0.latitude) } ?? "")
        _endManualLon = State(initialValue: initialEndCoord.map { String(format: "%.6f", $0.longitude) } ?? "")

        let initialMode = task?.resolvedTravelMode ?? .driving
        let initialMult = task?.resolvedSpeedMultiplier ?? 1.0
        let initialDist = task?.routeDistance ?? 0
        let initialDur = task?.routeDuration ?? (initialDist > 0 ? initialDist / SpeedModel.effectiveSpeed(mode: initialMode, speedMultiplier: initialMult) : 0)
        let preloadedCoords: [CLLocationCoordinate2D]
        if let existingTask = task, existingTask.action == .simulateRoute {
            preloadedCoords = ScheduledLocationManager.shared.loadRouteCoordinates(for: existingTask.id)
        } else {
            preloadedCoords = []
        }

        _routeTravelMode = State(initialValue: initialMode)
        _routeSpeedMultiplier = State(initialValue: initialMult)
        _routeDistance = State(initialValue: initialDist)
        _routeDuration = State(initialValue: initialDur)
        _routeCoordinates = State(initialValue: preloadedCoords)
        _stopOnArrival = State(initialValue: task?.stopOnArrival ?? false)
    }

    private var liveDraftTask: ScheduledLocation {
        buildDraftTask(isEnabledOverride: task?.isEnabled ?? true)
    }

    private var liveConflicts: [ScheduleConflict] {
        ScheduleConflictDetector.conflicts(for: liveDraftTask, against: existingTasks)
    }

    private var liveSuggestedStart: (hour: Int, minute: Int, oneOffDate: Date?)? {
        guard !liveConflicts.isEmpty else { return nil }
        return ScheduleConflictDetector.suggestedNextStart(for: liveDraftTask, against: existingTasks)
    }

    var body: some View {
        NavigationView {
            Form {
                if isRunningTask {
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
                    TextField("Name (e.g. Office)", text: $name)
                    Picker("Action", selection: $action) {
                        ForEach(ScheduledAction.allCases) { item in
                            Text(item.localizedTitle).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(isRunningTask)
                }

                if action == .setLocation {
                    locationSection
                } else if action == .simulateRoute {
                    routePointsSection
                        .disabled(isRunningTask)
                        .opacity(isRunningTask ? 0.6 : 1.0)
                    routeModeSection
                    if routeStartCoord != nil && routeEndCoord != nil {
                        routePreviewSection
                    }
                }

                Section(header: Text("Schedule")) {
                    Picker("Repeat", selection: $repeatRule) {
                        ForEach(ScheduleRepeatRule.allCases) { rule in
                            Text(rule.localizedTitle).tag(rule)
                        }
                    }
                    .pickerStyle(.segmented)
                    .disabled(isRunningTask)

                    if repeatRule == .once {
                        if isRunningTask || task != nil {
                            DatePicker(
                                "Date & Time",
                                selection: $oneOffDate,
                                displayedComponents: [.date, .hourAndMinute]
                            )
                            .disabled(isRunningTask)
                        } else {
                            DatePicker(
                                "Date & Time",
                                selection: $oneOffDate,
                                in: Date()...,
                                displayedComponents: [.date, .hourAndMinute]
                            )
                        }
                    } else {
                        DatePicker(
                            "Time",
                            selection: $time,
                            displayedComponents: .hourAndMinute
                        )
                        .disabled(isRunningTask)
                    }

                    if repeatRule == .weekly {
                        weekdaySelector
                            .disabled(isRunningTask)
                            .opacity(isRunningTask ? 0.6 : 1.0)
                    }

                    if action == .simulateRoute {
                        Toggle("Stop Simulation on Arrival", isOn: $stopOnArrival)
                        Text(stopOnArrival
                             ? "Stops simulated location automatically once the route finishes."
                             : "Keeps the simulated location at the destination after arrival.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    if action == .setLocation || action == .simulateRoute {
                        HStack {
                            Text("Altitude (m)")
                            Spacer()
                            TextField("0", text: $altitudeText)
                                .keyboardType(.numbersAndPunctuation)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 100)
                                .disabled(isRunningTask)
                        }
                        .opacity(isRunningTask ? 0.6 : 1.0)
                    }
                }

                if !liveConflicts.isEmpty {
                    conflictWarningSection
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
            .confirmationDialog(
                String(localized: "Schedule Conflict"),
                isPresented: $showSaveConflictDialog,
                titleVisibility: .visible
            ) {
                if let candidate = pendingSaveCandidate {
                    if let suggested = pendingSaveSuggestedStart {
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
                        if let runningConflict = pendingSaveConflicts.first(where: {
                            ScheduledLocationManager.shared.isTaskRunning($0.conflictingTask.id)
                        }) {
                            pendingSaveCandidate = nil
                            pendingSaveConflicts = []
                            pendingSaveSuggestedStart = nil
                            UIApplication.shared.alert(
                                title: String(localized: "Task Running"),
                                body: String(
                                    format: String(localized: "\"%@\" is currently running. Please manually stop it first before disabling it."),
                                    runningConflict.conflictingTask.name
                                )
                            )
                            return
                        }
                        let ids = pendingSaveConflicts.map { $0.conflictingTask.id }
                        commitSave(candidate, disablingIDs: ids)
                    }
                }

                Button("Modify Time", role: .cancel) {
                    pendingSaveCandidate = nil
                    pendingSaveConflicts = []
                    pendingSaveSuggestedStart = nil
                }
            } message: {
                Text(conflictDialogMessage(for: pendingSaveConflicts))
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .singleFavorite:
                FavoriteLocationPickerSheet(
                    title: String(localized: "Favorites"),
                    accentColor: .blue
                ) { item in
                    setCoordinate(CLLocationCoordinate2D(latitude: item.lat, longitude: item.long))
                    if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        name = item.name
                    }
                }
            case .routeStartFavorite:
                FavoriteLocationPickerSheet(
                    title: String(localized: "Select Start Point"),
                    accentColor: .green
                ) { item in
                    setRouteStart(
                        coord: CLLocationCoordinate2D(latitude: item.lat, longitude: item.long),
                        name: item.name
                    )
                }
            case .routeEndFavorite:
                FavoriteLocationPickerSheet(
                    title: String(localized: "Select Destination"),
                    accentColor: .red
                ) { item in
                    setRouteEnd(
                        coord: CLLocationCoordinate2D(latitude: item.lat, longitude: item.long),
                        name: item.name
                    )
                }
            }
        }
    }

    // MARK: - Single location section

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
                activeSheet = .singleFavorite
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

    // MARK: - Route points section

    @ViewBuilder
    private var routePointsSection: some View {
        Section(header: Text("Route Points")) {
            routeEndpointBlock(
                title: String(localized: "Start Point"),
                icon: "play.circle.fill",
                tint: .green,
                selectedName: routeStartName,
                selectedCoord: routeStartCoord,
                query: $routeStartQuery,
                isSearching: isSearchingRouteStart,
                results: routeStartResults,
                showManual: $showStartManual,
                manualLat: $startManualLat,
                manualLon: $startManualLon,
                manualCRS: $startManualCRS,
                onSearch: { searchRouteEndpoint(isStart: true) },
                onPickFavorite: { activeSheet = .routeStartFavorite },
                onSelectResult: { item in
                    let wgs = CoordTransform.mapToWgs84(item.placemark.coordinate, mode: .current)
                    setRouteStart(coord: wgs, name: item.name ?? String(localized: "Start"))
                },
                onApplyManual: { applyRouteManualCoordinate(isStart: true) }
            )

            HStack {
                Spacer()
                Button {
                    swapRouteEndpoints()
                } label: {
                    Label("Swap Start & Destination", systemImage: "arrow.up.arrow.down")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .disabled(routeStartCoord == nil && routeEndCoord == nil)
                Spacer()
            }

            routeEndpointBlock(
                title: String(localized: "Destination"),
                icon: "flag.checkered.circle.fill",
                tint: .red,
                selectedName: routeEndName,
                selectedCoord: routeEndCoord,
                query: $routeEndQuery,
                isSearching: isSearchingRouteEnd,
                results: routeEndResults,
                showManual: $showEndManual,
                manualLat: $endManualLat,
                manualLon: $endManualLon,
                manualCRS: $endManualCRS,
                onSearch: { searchRouteEndpoint(isStart: false) },
                onPickFavorite: { activeSheet = .routeEndFavorite },
                onSelectResult: { item in
                    let wgs = CoordTransform.mapToWgs84(item.placemark.coordinate, mode: .current)
                    setRouteEnd(coord: wgs, name: item.name ?? String(localized: "Destination"))
                },
                onApplyManual: { applyRouteManualCoordinate(isStart: false) }
            )
        }
    }

    @ViewBuilder
    private func routeEndpointBlock(
        title: String,
        icon: String,
        tint: Color,
        selectedName: String,
        selectedCoord: CLLocationCoordinate2D?,
        query: Binding<String>,
        isSearching: Bool,
        results: [MKMapItem],
        showManual: Binding<Bool>,
        manualLat: Binding<String>,
        manualLon: Binding<String>,
        manualCRS: Binding<CoordinateSystem>,
        onSearch: @escaping () -> Void,
        onPickFavorite: @escaping () -> Void,
        onSelectResult: @escaping (MKMapItem) -> Void,
        onApplyManual: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(tint)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button(action: onPickFavorite) {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                        Text("Favorites")
                            .font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.orange.opacity(0.15)))
                    .foregroundColor(.orange)
                }
                .buttonStyle(.borderless)
            }

            HStack {
                TextField("Search address or paste lat, lon...", text: query, onCommit: onSearch)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                if isSearching {
                    ProgressView()
                        .scaleEffect(0.8)
                } else {
                    Button(action: onSearch) {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.borderless)
                }
            }

            if !results.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(results.prefix(5).enumerated()), id: \.offset) { idx, item in
                        Button {
                            onSelectResult(item)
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
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderless)

                        if idx < min(results.count, 5) - 1 {
                            Divider()
                        }
                    }
                }
                .padding(.horizontal, 8)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(UIColor.tertiarySystemBackground))
                )
            }

            DisclosureGroup("Manual Coordinates", isExpanded: showManual) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        TextField("Latitude", text: manualLat)
                            .keyboardType(.numbersAndPunctuation)
                        Divider()
                        TextField("Longitude", text: manualLon)
                            .keyboardType(.numbersAndPunctuation)
                    }
                    Picker("Coordinate System", selection: manualCRS) {
                        ForEach(CoordinateSystem.allCases) { system in
                            Text(system.shortName).tag(system)
                        }
                    }
                    .pickerStyle(.segmented)
                    Button(action: onApplyManual) {
                        Label("Apply Coordinates", systemImage: "arrow.down.circle")
                            .font(.subheadline)
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.top, 4)
            }
            .font(.caption)
            .foregroundColor(.secondary)

            if let coord = selectedCoord {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundColor(.green)
                    if !selectedName.isEmpty {
                        Text(selectedName)
                            .font(.caption.weight(.medium))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Text(String(format: "%.5f, %.5f", coord.latitude, coord.longitude))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundColor(.secondary)
                }
            } else {
                Text("Not selected")
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Travel mode & speed section

    @ViewBuilder
    private var routeModeSection: some View {
        Section(header: Text("Travel Mode")) {
            HStack(spacing: 10) {
                ForEach(TravelMode.allCases, id: \.self) { mode in
                    Button {
                        guard routeTravelMode != mode else { return }
                        routeTravelMode = mode
                        updateDurationForCurrentSpeed()
                        if routeStartCoord != nil && routeEndCoord != nil {
                            calculateRoutes()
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
                                .fill(routeTravelMode == mode
                                      ? Color.accentColor.opacity(0.18)
                                      : Color(UIColor.tertiarySystemFill))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .stroke(routeTravelMode == mode ? Color.accentColor : Color.clear, lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.borderless)
                    .foregroundColor(routeTravelMode == mode ? .accentColor : .primary)
                }
            }
            .padding(.vertical, 2)
            .disabled(isRunningTask)
            .opacity(isRunningTask ? 0.6 : 1.0)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Speed")
                    Spacer()
                    Text("\(String(format: "%.1f", routeSpeedMultiplier))x (\(routeTravelMode.formattedSpeed(multiplier: routeSpeedMultiplier)))")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                Slider(value: $routeSpeedMultiplier, in: 0.1...10.0, step: 0.1)
                    .onChange(of: routeSpeedMultiplier) { _ in
                        updateDurationForCurrentSpeed()
                    }
            }
        }
    }

    // MARK: - Route preview & ETA section

    @ViewBuilder
    private var routePreviewSection: some View {
        Section(header: Text("Route Preview")) {
            if isCalculatingRoute {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Calculating route…")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            } else if let error = routeErrorMessage {
                VStack(alignment: .leading, spacing: 8) {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                    Button {
                        calculateRoutes()
                    } label: {
                        Label("Retry", systemImage: "arrow.clockwise")
                    }
                }
            } else if routeCoordinates.count >= 2 {
                let effectiveSpeed = SpeedModel.effectiveSpeed(mode: routeTravelMode, speedMultiplier: routeSpeedMultiplier)
                let previewDuration = max(routeDuration > 0 ? routeDuration : (routeDistance / effectiveSpeed), 1.0)
                let draft = liveDraftTask

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Distance")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(ScheduledLocation.formatDistance(routeDistance))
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
                        if !isRunningTask {
                            Button {
                                calculateRoutes()
                            } label: {
                                Label("Recalculate", systemImage: "arrow.clockwise")
                                    .font(.caption)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                .padding(.vertical, 2)

                if calculatedRoutes.count > 1 {
                    ForEach(calculatedRoutes) { option in
                        let optionDuration = max(option.route.distance / effectiveSpeed, 1.0)
                        Button {
                            selectCalculatedRoute(at: option.index)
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
                                if selectedRouteIndex == option.index {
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
                    calculateRoutes()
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
            ForEach(liveConflicts) { conflict in
                VStack(alignment: .leading, spacing: 2) {
                    Text(conflict.conflictingTask.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.orange)
                    Text(conflict.conflictingTask.repeatDescription)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            if let suggested = liveSuggestedStart {
                let suggestedText: String = {
                    if repeatRule == .once, let date = suggested.oneOffDate {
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

    // MARK: - Single location actions

    private func performSearch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        if let parsed = CoordTransform.parseCoordinateString(query) {
            let converted = CoordTransform.toWgs84(
                CLLocationCoordinate2D(latitude: parsed.lat, longitude: parsed.lon),
                from: manualCRS
            )
            setCoordinate(converted)
            searchResults = []
            searchText = ""
            return
        }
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
        let wgs = CoordTransform.mapToWgs84(item.placemark.coordinate, mode: .current)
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

    // MARK: - Route actions

    private func searchRouteEndpoint(isStart: Bool) {
        let rawQuery = (isStart ? routeStartQuery : routeEndQuery)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawQuery.isEmpty else { return }

        // Auto-detect pasted coordinates before issuing a network search.
        if let parsed = CoordTransform.parseCoordinateString(rawQuery) {
            let crs = isStart ? startManualCRS : endManualCRS
            let wgs = CoordTransform.toWgs84(
                CLLocationCoordinate2D(latitude: parsed.lat, longitude: parsed.lon),
                from: crs
            )
            let label = String(format: "%.4f, %.4f", wgs.latitude, wgs.longitude)
            if isStart {
                setRouteStart(coord: wgs, name: label)
            } else {
                setRouteEnd(coord: wgs, name: label)
            }
            return
        }

        if isStart { isSearchingRouteStart = true } else { isSearchingRouteEnd = true }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = rawQuery
        MKLocalSearch(request: request).start { response, _ in
            DispatchQueue.main.async {
                if isStart {
                    isSearchingRouteStart = false
                    routeStartResults = response?.mapItems ?? []
                } else {
                    isSearchingRouteEnd = false
                    routeEndResults = response?.mapItems ?? []
                }
                if (response?.mapItems ?? []).isEmpty {
                    UIApplication.shared.alert(body: String(
                        format: String(localized: "No results found for '%@'"),
                        rawQuery
                    ))
                }
            }
        }
    }

    private func applyRouteManualCoordinate(isStart: Bool) {
        let latText = (isStart ? startManualLat : endManualLat).trimmingCharacters(in: .whitespaces)
        let lonText = (isStart ? startManualLon : endManualLon).trimmingCharacters(in: .whitespaces)
        let crs = isStart ? startManualCRS : endManualCRS
        guard let lat = Double(latText),
              let lon = Double(lonText),
              (-90...90).contains(lat),
              (-180...180).contains(lon) else {
            UIApplication.shared.alert(body: String(localized: "Enter a valid latitude and longitude."))
            return
        }
        let wgs = CoordTransform.toWgs84(CLLocationCoordinate2D(latitude: lat, longitude: lon), from: crs)
        let label = String(format: "%.4f, %.4f", wgs.latitude, wgs.longitude)
        if isStart {
            setRouteStart(coord: wgs, name: label)
        } else {
            setRouteEnd(coord: wgs, name: label)
        }
    }

    private func setRouteStart(coord: CLLocationCoordinate2D, name: String) {
        routeStartCoord = coord
        routeStartName = name
        startManualLat = String(format: "%.6f", coord.latitude)
        startManualLon = String(format: "%.6f", coord.longitude)
        routeStartResults = []
        routeStartQuery = ""
        if routeEndCoord != nil {
            calculateRoutes()
        }
    }

    private func setRouteEnd(coord: CLLocationCoordinate2D, name: String) {
        routeEndCoord = coord
        routeEndName = name
        endManualLat = String(format: "%.6f", coord.latitude)
        endManualLon = String(format: "%.6f", coord.longitude)
        routeEndResults = []
        routeEndQuery = ""
        if routeStartCoord != nil {
            calculateRoutes()
        }
    }

    private func swapRouteEndpoints() {
        let oldStartCoord = routeStartCoord
        let oldStartName = routeStartName
        let oldStartLat = startManualLat
        let oldStartLon = startManualLon

        routeStartCoord = routeEndCoord
        routeStartName = routeEndName
        startManualLat = endManualLat
        startManualLon = endManualLon

        routeEndCoord = oldStartCoord
        routeEndName = oldStartName
        endManualLat = oldStartLat
        endManualLon = oldStartLon

        routeStartResults = []
        routeEndResults = []
        if routeStartCoord != nil && routeEndCoord != nil {
            calculateRoutes()
        } else {
            calculatedRoutes = []
            routeCoordinates = []
            routeDistance = 0
            routeDuration = 0
        }
    }

    private func calculateRoutes() {
        guard let startWgs = routeStartCoord, let endWgs = routeEndCoord else { return }
        routeRequestToken += 1
        let token = routeRequestToken
        isCalculatingRoute = true
        routeErrorMessage = nil

        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: CoordTransform.wgs84ToMap(startWgs, mode: .current)))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: CoordTransform.wgs84ToMap(endWgs, mode: .current)))
        request.transportType = routeTravelMode.transportType
        request.requestsAlternateRoutes = true

        MKDirections(request: request).calculate { response, error in
            DispatchQueue.main.async {
                guard token == routeRequestToken else { return }
                isCalculatingRoute = false
                if let error = error {
                    calculatedRoutes = []
                    routeCoordinates = []
                    routeDistance = 0
                    routeDuration = 0
                    routeErrorMessage = String(format: String(localized: "Route error: %@"), error.localizedDescription)
                    return
                }
                guard let routes = response?.routes, !routes.isEmpty else {
                    calculatedRoutes = []
                    routeCoordinates = []
                    routeDistance = 0
                    routeDuration = 0
                    routeErrorMessage = String(localized: "No route found")
                    return
                }

                calculatedRoutes = routes.enumerated().map { idx, route in
                    let count = route.polyline.pointCount
                    var mapCoords = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: count)
                    route.polyline.getCoordinates(&mapCoords, range: NSRange(location: 0, length: count))
                    let wgsCoords = mapCoords.map { CoordTransform.mapToWgs84($0, mode: .current) }
                    return CalculatedRouteOption(index: idx, route: route, wgsCoordinates: wgsCoords)
                }
                selectCalculatedRoute(at: 0)
            }
        }
    }

    private func selectCalculatedRoute(at index: Int) {
        guard index >= 0 && index < calculatedRoutes.count else { return }
        selectedRouteIndex = index
        let option = calculatedRoutes[index]
        routeCoordinates = option.wgsCoordinates
        routeDistance = option.route.distance
        updateDurationForCurrentSpeed()
    }

    private func updateDurationForCurrentSpeed() {
        let effectiveSpeed = SpeedModel.effectiveSpeed(mode: routeTravelMode, speedMultiplier: routeSpeedMultiplier)
        if routeDistance > 0 {
            routeDuration = max(routeDistance / effectiveSpeed, 1.0)
        } else {
            routeDuration = 0
        }
    }

    // MARK: - Draft & Save

    private func buildDraftTask(isEnabledOverride: Bool) -> ScheduledLocation {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = task ?? ScheduledLocation(name: "")
        updated.isEnabled = isEnabledOverride

        switch action {
        case .setLocation:
            updated.name = trimmedName.isEmpty ? String(localized: "Scheduled Location") : trimmedName
        case .simulateRoute:
            if trimmedName.isEmpty {
                if !routeStartName.isEmpty && !routeEndName.isEmpty {
                    updated.name = "\(routeStartName) → \(routeEndName)"
                } else {
                    updated.name = String(localized: "Scheduled Route")
                }
            } else {
                updated.name = trimmedName
            }
        case .stopSimulation:
            updated.name = trimmedName.isEmpty ? String(localized: "Stop Simulation") : trimmedName
        }

        updated.action = action
        updated.altitude = Double(altitudeText) ?? 0

        if action == .setLocation {
            updated.latitude = latitude
            updated.longitude = longitude
        } else if action == .simulateRoute {
            updated.routeStartName = routeStartName.isEmpty ? String(localized: "Start") : routeStartName
            updated.routeStartLat = routeStartCoord?.latitude
            updated.routeStartLon = routeStartCoord?.longitude
            updated.routeEndName = routeEndName.isEmpty ? String(localized: "Destination") : routeEndName
            updated.routeEndLat = routeEndCoord?.latitude
            updated.routeEndLon = routeEndCoord?.longitude
            updated.routeTravelMode = routeTravelMode.rawValue
            updated.routeSpeedMultiplier = routeSpeedMultiplier
            updated.routeDistance = routeDistance
            let effectiveSpeed = SpeedModel.effectiveSpeed(mode: routeTravelMode, speedMultiplier: routeSpeedMultiplier)
            updated.routeDuration = max(routeDuration > 0 ? routeDuration : (routeDistance / effectiveSpeed), 1.0)
            updated.stopOnArrival = stopOnArrival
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
        return updated
    }

    private func save() {
        let noticeTitle = String(localized: "Notice")
        if action == .setLocation && !hasCoordinate {
            UIApplication.shared.alert(title: noticeTitle, body: String(localized: "Please select a location first."))
            return
        }
        if action == .simulateRoute {
            if isCalculatingRoute {
                UIApplication.shared.alert(title: noticeTitle, body: String(localized: "Please wait for route calculation to finish."))
                return
            }
            guard routeStartCoord != nil, routeEndCoord != nil else {
                UIApplication.shared.alert(title: noticeTitle, body: String(localized: "Please select both a start point and a destination."))
                return
            }
            guard routeCoordinates.count >= 2 else {
                UIApplication.shared.alert(title: noticeTitle, body: String(localized: "Please calculate a valid route before saving."))
                return
            }
        }
        if repeatRule == .weekly && weekdays.isEmpty {
            UIApplication.shared.alert(title: noticeTitle, body: String(localized: "Select at least one weekday."))
            return
        }
        if !isRunningTask && repeatRule == .once && oneOffDate <= Date() {
            UIApplication.shared.alert(title: noticeTitle, body: String(localized: "Please choose a future date and time."))
            return
        }

        let updated = buildDraftTask(isEnabledOverride: task?.isEnabled ?? true)
        if updated.isEnabled && !isRunningTask {
            let conflicts = ScheduleConflictDetector.conflicts(for: updated, against: existingTasks)
            if !conflicts.isEmpty {
                pendingSaveCandidate = updated
                pendingSaveConflicts = conflicts
                pendingSaveSuggestedStart = ScheduleConflictDetector.suggestedNextStart(
                    for: updated,
                    against: existingTasks
                )
                showSaveConflictDialog = true
                return
            }
        }

        commitSave(updated, disablingIDs: [])
    }

    private func commitSave(_ updated: ScheduledLocation, disablingIDs: [UUID]) {
        let coordsToPersist: [CLLocationCoordinate2D]? = updated.action == .simulateRoute ? routeCoordinates : nil
        onSave(updated, coordsToPersist, disablingIDs)
        dismiss()
    }
}
