//
//  FloatingQuickMenu.swift
//  Andromeda
//
//  Developed by son3ra1n.
//

import SwiftUI

enum QuickMenuAction: String, CaseIterable {
    case search = "Search"
    case favorites = "Favorites"
    case appProfiles = "Apps"
    case joystick = "Joystick"
    case route = "Route"
    case altitude = "Altitude"
    case timer = "Timer"
    case schedule = "Schedule"
    case stop = "Stop"
    
    var localizedTitle: String {
        switch self {
        case .search: return String(localized: "Search")
        case .favorites: return String(localized: "Favorites")
        case .appProfiles: return String(localized: "Apps")
        case .joystick: return String(localized: "Joystick")
        case .route: return String(localized: "Route")
        case .altitude: return String(localized: "Altitude")
        case .timer: return String(localized: "Timer")
        case .schedule: return String(localized: "Scheduled Location")
        case .stop: return String(localized: "Stop")
        }
    }

    var icon: String {
        switch self {
        case .search: return "magnifyingglass"
        case .favorites: return "star.fill"
        case .appProfiles: return "apps.iphone"
        case .joystick: return "gamecontroller.fill"
        case .route: return "car.fill"
        case .altitude: return "mountain.2.fill"
        case .timer: return "timer"
        case .schedule: return "calendar.badge.clock"
        case .stop: return "location.slash.fill"
        }
    }
    
    var color: Color {
        switch self {
        case .search: return .indigo
        case .favorites: return .orange
        case .appProfiles: return .cyan
        case .joystick: return .green
        case .route: return .blue
        case .altitude: return .purple
        case .timer: return .orange
        case .schedule: return .teal
        case .stop: return .red
        }
    }
}

struct FloatingQuickMenu: View {
    let onAction: (QuickMenuAction) -> Void
    var joystickActive: Bool
    var timerActive: Bool
    var isSimulating: Bool = false
    
    private let actions = QuickMenuAction.allCases

    private func resolvedTitle(for action: QuickMenuAction) -> String {
        if action == .stop && !isSimulating {
            return String(localized: "quick_menu.start", defaultValue: "Start")
        }
        return action.localizedTitle
    }

    private func resolvedIcon(for action: QuickMenuAction) -> String {
        if action == .stop && !isSimulating {
            return "play.fill"
        }
        return action.icon
    }

    private func resolvedColor(for action: QuickMenuAction) -> Color {
        if action == .stop && !isSimulating {
            return .green
        }
        return action.color
    }

    private func resolvedActive(for action: QuickMenuAction) -> Bool {
        switch action {
        case .joystick: return joystickActive
        case .timer: return timerActive
        case .stop: return isSimulating
        default: return false
        }
    }
    
    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 8) {
                ForEach(actions, id: \.self) { action in
                    let isActive = resolvedActive(for: action)
                    let title = resolvedTitle(for: action)
                    let icon = resolvedIcon(for: action)
                    let color = resolvedColor(for: action)
                    
                    Button(action: {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onAction(action)
                    }) {
                        HStack(spacing: 6) {
                            Text(title)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(.white.opacity(0.9))
                                .lineLimit(1)
                            
                            Image(systemName: icon)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(isActive ? color : color.opacity(0.75))
                                .shadow(color: color.opacity(isActive ? 0.5 : 0.25), radius: isActive ? 8 : 4, x: 0, y: 3)
                        )
                        .overlay(
                            Capsule()
                                .stroke(Color.white.opacity(isActive ? 0.4 : 0.15), lineWidth: 1)
                        )
                        .scaleEffect(isActive ? 1.05 : 1.0)
                        .animation(.spring(response: 0.25), value: isActive)
                        .animation(.spring(response: 0.25), value: isSimulating)
                    }
                }
            }
            .padding(.vertical, 4)
        }
        .frame(maxHeight: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }
}
