//
//  ScheduledTaskRow.swift
//  Andromeda
//

import SwiftUI
import AndromedaCore

struct ScheduledTaskRow: View {
    let task: ScheduledLocation
    let isRunning: Bool
    let isPaused: Bool
    let hasConflict: Bool
    let onEdit: () -> Void
    let onToggle: (Bool) -> Void
    let onDelete: () -> Void
    let onShowOnMap: () -> Void

    var body: some View {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(task.name)
                            .font(.headline)

                        if isRunning {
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
                .onTapGesture { onEdit() }

                Spacer()

                Toggle("", isOn: Binding(
                    get: { task.isEnabled },
                    set: { newValue in
                        onToggle(newValue)
                    }
                ))
                .labelsHidden()
            }
            .padding(.vertical, 2)
            .opacity(task.isEnabled ? 1 : 0.55)
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                Button {
                    onEdit()
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
                .tint(.blue)
                if task.action == .simulateRoute {
                    Button {
                        onShowOnMap()
                    } label: {
                        Label("Show on Map", systemImage: "map")
                    }
                    .tint(.teal)
                }
            }
            .contextMenu {
                if task.action == .simulateRoute {
                    Button {
                        onShowOnMap()
                    } label: {
                        Label("Show on Map", systemImage: "map")
                    }
                }
                Button {
                    onEdit()
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
    }
}
