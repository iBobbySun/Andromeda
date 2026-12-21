//
//  RouteSimCards.swift
//  Andromeda
//
//  Presentational cards and sheets used by RouteSimSheet.
//

import SwiftUI
import AndromedaCore

struct RouteSimLoadedSummaryCard: View {
    @ObservedObject var routeSimulator: RouteSimulator

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: routeSimulator.currentRouteSource == .gpx ? "doc.richtext.fill" : "star.fill")
                .font(.title2)
                .foregroundColor(routeSimulator.currentRouteSource == .gpx ? .indigo : .orange)
                .frame(width: 40, height: 40)
                .background(Color.indigo.opacity(0.12))
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text(routeSimulator.currentRouteName.isEmpty ? String(localized: "Loaded Route") : routeSimulator.currentRouteName)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                HStack(spacing: 12) {
                    Text(formattedDistance(routeSimulator.currentRouteDistance))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("\(routeSimulator.totalPoints) \(String(localized: "pts"))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("\(String(localized: "ETA:")) \(routeSimulator.estimatedTime)")
                        .font(.caption)
                        .foregroundColor(.accentColor)
                }
            }
            Spacer()
        }
        .padding(12)
        .background(.ultraThinMaterial)
        .cornerRadius(14)
        .padding(.horizontal)
    }

    private func formattedDistance(_ meters: Double) -> String {
        if meters >= 1000 {
            return String(format: "%.1f km", meters / 1000.0)
        }
        return String(format: "%.0f m", meters)
    }
}

struct RouteSimOptionCard: View {
    let option: RouteOption
    let index: Int
    let isSelected: Bool
    let speedMultiplier: Double
    let estimatedTime: String
    let onSelect: () -> Void

    var body: some View {
        let routeColors: [Color] = [.blue, .orange, .purple, .pink]
        let color = routeColors[index % routeColors.count]

        Button(action: onSelect) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(color)
                    .frame(width: 6, height: 50)

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(option.name)
                            .font(.subheadline)
                            .fontWeight(.semibold)
                        if index == 0 {
                            Text("FASTEST")
                                .font(.system(size: 9, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.2))
                                .foregroundColor(.green)
                                .cornerRadius(4)
                        }
                    }

                    HStack(spacing: 16) {
                        HStack(spacing: 4) {
                            Image(systemName: "ruler")
                                .font(.caption2)
                            Text(option.distanceText)
                                .font(.caption)
                        }
                        .foregroundColor(.secondary)

                        HStack(spacing: 4) {
                            Image(systemName: "clock")
                                .font(.caption2)
                            Text(option.etaText)
                                .font(.caption)
                        }
                        .foregroundColor(.secondary)

                        HStack(spacing: 4) {
                            Image(systemName: "point.3.connected.trianglepath.dotted")
                                .font(.caption2)
                            Text("\(option.route.polyline.pointCount) \(String(localized: "pts"))")
                                .font(.caption)
                        }
                        .foregroundColor(.secondary)
                    }

                    if speedMultiplier != 1.0 {
                        HStack(spacing: 4) {
                            Image(systemName: "speedometer")
                                .font(.caption2)
                            Text("\(String(format: "%.1f", speedMultiplier))x: \(estimatedTime)")
                                .font(.caption)
                                .foregroundColor(.accentColor)
                        }
                    }
                }

                Spacer()

                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.accentColor)
                        .font(.title3)
                }
            }
            .padding(12)
            .background(.ultraThinMaterial)
            .cornerRadius(14)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isSelected ? color : Color.white.opacity(0.2), lineWidth: 2)
            )
        }
        .foregroundColor(.primary)
        .padding(.horizontal)
    }
}

struct RouteSimScheduledStatusCard: View {
    let active: ScheduledLocationManager.ActiveDaemonRoute
    @ObservedObject var scheduleManager: ScheduledLocationManager
    let onStop: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: active.isPaused ? "pause.circle.fill" : "calendar.badge.clock")
                        .foregroundColor(active.isPaused ? .orange : .teal)
                    Text(active.taskName.isEmpty ? String(localized: "Scheduled Route") : active.taskName)
                        .font(.headline)
                        .lineLimit(1)
                    Spacer()
                    Text("\(Int((active.progress * 100).rounded()))%")
                        .font(.title3)
                        .fontWeight(.bold)
                        .foregroundColor(active.isPaused ? .orange : .teal)
                }

                if !active.startName.isEmpty || !active.endName.isEmpty {
                    HStack {
                        Text("\(active.startName) → \(active.endName)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                        Spacer()
                    }
                }

                ProgressView(value: active.progress)
                    .progressViewStyle(LinearProgressViewStyle(tint: active.isPaused ? .orange : .teal))

                HStack {
                    Text(active.isPaused
                         ? String(localized: "Paused")
                         : String(format: String(localized: "Scheduled Route · %.1fx"), active.speedMultiplier))
                        .font(.caption)
                        .foregroundColor(active.isPaused ? .orange : .secondary)
                    Spacer()
                    if !active.isPaused {
                        let eta = scheduleManager.projectedEndDate(for: active, atSpeedMultiplier: active.speedMultiplier)
                        Text(String(format: String(localized: "ETA: %@"), ScheduledLocation.timeFormatter.string(from: eta)))
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }
            }

            HStack(spacing: 12) {
                Button(action: {
                    scheduleManager.toggleActiveDaemonRoutePause()
                }) {
                    HStack {
                        Image(systemName: active.isPaused ? "play.fill" : "pause.fill")
                        Text(active.isPaused ? String(localized: "Resume") : String(localized: "Pause"))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.orange)
                    )
                    .foregroundColor(.white)
                    .font(.subheadline.weight(.semibold))
                }

                Button(action: onStop) {
                    HStack {
                        Image(systemName: "stop.fill")
                        Text("Stop")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.red)
                    )
                    .foregroundColor(.white)
                    .font(.subheadline.weight(.semibold))
                }
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(UIColor.secondarySystemBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke((active.isPaused ? Color.orange : Color.teal).opacity(0.35), lineWidth: 1.5)
        )
        .padding(.horizontal)
    }
}

struct RouteSimSimulationStatusCard: View {
    @ObservedObject var routeSimulator: RouteSimulator
    let selectedMode: TravelMode
    let onStop: () -> Void
    let onPrepareSave: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: selectedMode.icon)
                        .foregroundColor(.accentColor)
                    Text("Route in Progress")
                        .font(.headline)
                    Spacer()
                    Text("\(Int(routeSimulator.progress * 100))%")
                        .font(.title3)
                        .fontWeight(.bold)
                        .foregroundColor(.accentColor)
                }

                ProgressView(value: routeSimulator.progress)
                    .progressViewStyle(LinearProgressViewStyle(tint: .accentColor))

                HStack {
                    Text("\(String(localized: "Point")) \(routeSimulator.currentPointIndex)/\(routeSimulator.totalPoints)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("\(String(localized: "ETA:")) \(routeSimulator.estimatedTime)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(UIColor.secondarySystemBackground))
            )

            HStack(spacing: 12) {
                Button(action: {
                    routeSimulator.togglePause()
                }) {
                    HStack {
                        Image(systemName: routeSimulator.isPaused ? "play.fill" : "pause.fill")
                        Text(routeSimulator.isPaused ? String(localized: "Resume") : String(localized: "Pause"))
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color.orange)
                    )
                    .foregroundColor(.white)
                    .font(.headline)
                }

                Button(action: onStop) {
                    HStack {
                        Image(systemName: "stop.fill")
                        Text("Stop")
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color.red)
                    )
                    .foregroundColor(.white)
                    .font(.headline)
                }
            }

            Button(action: onPrepareSave) {
                HStack {
                    Image(systemName: "star.fill")
                    Text("Save Current Route to Favorites")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(Color.indigo.opacity(0.15))
                )
                .foregroundColor(.indigo)
                .font(.subheadline.weight(.semibold))
            }

            if let pos = routeSimulator.currentPosition {
                HStack {
                    Image(systemName: "location.fill")
                        .foregroundColor(.blue)
                    Text(String(format: "%.5f, %.5f", pos.latitude, pos.longitude))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.horizontal)
    }
}

struct RouteSimSaveRouteSheet: View {
    @Binding var saveRouteName: String
    let distanceText: String
    let travelMode: TravelMode
    let onCommit: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Route Name")) {
                    TextField("e.g. Home to Office", text: $saveRouteName)
                }
                Section(header: Text("Route Info")) {
                    HStack {
                        Text("Distance")
                        Spacer()
                        Text(distanceText)
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Travel Mode")
                        Spacer()
                        Text(travelMode.localizedName)
                            .foregroundColor(.secondary)
                    }
                }
                Section {
                    Button(action: onCommit) {
                        HStack {
                            Image(systemName: "star.fill")
                            Text("Save Route")
                        }
                        .foregroundColor(.indigo)
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
            }
            .navigationTitle("Save Route")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { onCancel() }
                }
            }
        }
    }
}
