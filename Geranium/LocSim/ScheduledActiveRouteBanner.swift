//
//  ScheduledActiveRouteBanner.swift
//  Andromeda
//
//  Active scheduled route section shown at the top of the scheduled tasks list.
//

import SwiftUI
import AndromedaCore

struct ScheduledActiveRouteBanner: View {
    let active: ScheduledLocationManager.ActiveDaemonRoute
    @ObservedObject var manager: ScheduledLocationManager
    let onFocusActiveRoute: (() -> Void)?

    // Live speed slider state for the currently executing daemon route.
    @State private var activeSpeedDraft: Double = 1.0
    @State private var activeSpeedTaskID: String = ""
    @State private var isDraggingActiveSpeed: Bool = false

    var body: some View {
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
}
