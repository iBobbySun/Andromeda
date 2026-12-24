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

                Section {
                    Button {
                        activeSheet = .add
                    } label: {
                        Label("Add Scheduled Task", systemImage: "plus.circle.fill")
                            .font(.subheadline.weight(.semibold))
                    }
                }

                if let activeRoute = manager.daemonStatus?.activeRoute {
                    ScheduledActiveRouteBanner(
                        active: activeRoute,
                        manager: manager,
                        onFocusActiveRoute: onFocusActiveRoute
                    )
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
                            ScheduledTaskRow(
                                task: task,
                                isRunning: manager.daemonStatus?.activeRoute?.taskID == task.id.uuidString,
                                isPaused: manager.daemonStatus?.activeRoute?.isPaused == true,
                                hasConflict: task.isEnabled && ScheduleConflictDetector.hasConflict(task: task, in: manager.tasks),
                                onEdit: { activeSheet = .edit(task) },
                                onToggle: { newValue in handleToggle(task: task, enabled: newValue) },
                                onDelete: { handleDelete(task: task) },
                                onShowOnMap: {
                                    if manager.daemonStatus?.activeRoute?.taskID == task.id.uuidString {
                                        onFocusActiveRoute?()
                                    } else {
                                        onShowRouteOnMap?(task)
                                    }
                                }
                            )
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
                ToolbarItemGroup(placement: .navigationBarTrailing) {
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
                    .accessibilityLabel("Add Scheduled Task")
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
        if task.repeatRule == .once {
            guard let date = task.oneOffDate, date > Date() else {
                UIApplication.shared.alert(
                    title: String(localized: "Notice"),
                    body: String(localized: "Please choose a future date and time.")
                )
                return
            }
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
