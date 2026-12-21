//
//  LocSimMapControls.swift
//  Andromeda
//
//  Bottom map controls: route controls, auto-stop timer capsule and the
//  locate button.
//

import SwiftUI
import AndromedaCore

struct LocSimMapControls: View {
    @ObservedObject var routeSimulator: RouteSimulator
    @ObservedObject var scheduleManager: ScheduledLocationManager
    let hasUnstartedPlannedRoute: Bool
    let timerActive: Bool
    let timerText: String
    let onToggleRoutePause: () -> Void
    let onStopRoute: () -> Void
    let onToggleScheduledPause: () -> Void
    let onStopScheduledRoute: (ScheduledLocationManager.ActiveDaemonRoute) -> Void
    let onShowScheduledLocations: () -> Void
    let onStartRoute: () -> Void
    let onClearRoute: () -> Void
    let onCancelTimer: () -> Void
    let onCenterLocation: () -> Void

    var body: some View {
        VStack {
            Spacer()
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    if routeSimulator.isSimulating {
                        HStack(spacing: 8) {
                            mapCapsuleButton(
                                title: routeSimulator.isPaused ? "Resume" : "Pause",
                                icon: routeSimulator.isPaused ? "play.fill" : "pause.fill",
                                color: .orange
                            ) {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                onToggleRoutePause()
                            }

                            mapCapsuleButton(
                                title: "Stop Route",
                                icon: "stop.fill",
                                color: .red,
                                action: onStopRoute
                            )

                            Text("\(Int(routeSimulator.progress * 100))%")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundColor(.primary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 9)
                                .background(.ultraThinMaterial)
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule()
                                        .stroke(Color.white.opacity(0.25), lineWidth: 1)
                                )
                                .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 3)
                        }
                    } else if let activeScheduled = scheduleManager.daemonStatus?.activeRoute {
                        HStack(spacing: 8) {
                            mapCapsuleButton(
                                title: activeScheduled.isPaused ? "Resume" : "Pause",
                                icon: activeScheduled.isPaused ? "play.fill" : "pause.fill",
                                color: .orange
                            ) {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                onToggleScheduledPause()
                            }

                            mapCapsuleButton(
                                title: "Stop Route",
                                icon: "stop.fill",
                                color: .red
                            ) {
                                onStopScheduledRoute(activeScheduled)
                            }

                            Button(action: {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                onShowScheduledLocations()
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: activeScheduled.isPaused ? "pause.circle.fill" : "calendar.badge.clock")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(activeScheduled.isPaused ? .orange : .teal)
                                    Text("\(Int((activeScheduled.progress * 100).rounded()))%")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundColor(.primary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 9)
                                .background(.ultraThinMaterial)
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule()
                                        .stroke(Color.white.opacity(0.25), lineWidth: 1)
                                )
                                .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 3)
                            }
                        }
                    } else if routeSimulator.hasLoadedRoute || hasUnstartedPlannedRoute {
                        HStack(spacing: 8) {
                            if routeSimulator.hasLoadedRoute {
                                mapCapsuleButton(
                                    title: "Start Route",
                                    icon: "play.fill",
                                    color: .green,
                                    action: onStartRoute
                                )
                            }

                            if hasUnstartedPlannedRoute {
                                mapCapsuleButton(
                                    title: "Clear Route",
                                    icon: "xmark.circle.fill",
                                    color: .red,
                                    action: onClearRoute
                                )
                            }
                        }
                    }

                    if timerActive {
                        HStack(spacing: 8) {
                            Image(systemName: "timer")
                                .foregroundColor(.orange)
                            Text(timerText)
                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                            Button(action: onCancelTimer) {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.red.opacity(0.8))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial)
                        .cornerRadius(20)
                        .shadow(color: .black.opacity(0.15), radius: 8)
                    }
                }

                Spacer()

                Button(action: onCenterLocation) {
                    Image(systemName: "location.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.blue)
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial)
                        .clipShape(Circle())
                        .overlay(
                            Circle()
                                .stroke(Color.white.opacity(0.25), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.18), radius: 8, x: 0, y: 3)
                }
                .accessibilityLabel(Text("My Location"))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
    }

    @ViewBuilder
    private func mapCapsuleButton(
        title: LocalizedStringKey,
        icon: String,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
            }
            .foregroundColor(color)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.ultraThinMaterial)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(color.opacity(0.35), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.15), radius: 8, x: 0, y: 3)
        }
    }
}
