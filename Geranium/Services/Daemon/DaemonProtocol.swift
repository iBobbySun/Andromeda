//
//  DaemonProtocol.swift
//  Andromeda
//
//  Data transfer objects exchanged between the app and GeraniumRootHelper.
//  The JSON field names and the v4 protocol are frozen; do not rename keys
//  without updating RootHelper/RHScheduler.m and RHRoutePlayer.m and bumping the protocol version.
//

import Foundation
import AndromedaCore

enum DaemonProtocol {
    /// Wire protocol version understood by the bundled GeraniumRootHelper.
    static let currentVersion = 4
}

/// Wire format understood by `GeraniumRootHelper schedulefire` (schedules.json).
struct DaemonSchedulePayload: Codable {
    let id: String
    let name: String
    let enabled: Bool
    let action: String
    let latitude: Double
    let longitude: Double
    let altitude: Double
    let repeatRule: String
    let hour: Int
    let minute: Int
    let weekdays: [Int]
    let year: Int?
    let month: Int?
    let day: Int?

    // Scheduled route fields (present only when action == "simulateRoute").
    let routeFile: String?
    let routeSpeedMps: Double?
    let routeSpeedMultiplier: Double?
    let routeDuration: Double?
    let routeTravelMode: String?
    let routeStartName: String?
    let routeEndName: String?
    let stopOnArrival: Bool?

    enum CodingKeys: String, CodingKey {
        case id, name, enabled, action, latitude, longitude, altitude
        case repeatRule = "repeat"
        case hour, minute, weekdays, year, month, day
        case routeFile, routeSpeedMps, routeSpeedMultiplier, routeDuration, routeTravelMode
        case routeStartName, routeEndName, stopOnArrival
    }

    init(task: ScheduledLocation, calendar: Calendar) {
        id = task.id.uuidString
        name = task.name
        enabled = task.isEnabled
        action = task.action.rawValue
        latitude = task.latitude
        longitude = task.longitude
        altitude = task.altitude
        repeatRule = task.repeatRule.rawValue
        hour = task.hour
        minute = task.minute
        weekdays = task.weekdays
        if task.repeatRule == .once, let date = task.oneOffDate {
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            year = components.year
            month = components.month
            day = components.day
        } else {
            year = nil
            month = nil
            day = nil
        }

        if task.action == .simulateRoute {
            routeFile = task.routeRelativeFilePath
            routeSpeedMps = task.effectiveSpeedMps
            routeSpeedMultiplier = task.resolvedSpeedMultiplier
            routeDuration = task.effectiveDurationSeconds
            routeTravelMode = task.resolvedTravelMode.rawValue
            routeStartName = task.routeStartName
            routeEndName = task.routeEndName
            stopOnArrival = task.stopOnArrival
        } else {
            routeFile = nil
            routeSpeedMps = nil
            routeSpeedMultiplier = nil
            routeDuration = nil
            routeTravelMode = nil
            routeStartName = nil
            routeEndName = nil
            stopOnArrival = nil
        }
    }
}

/// Payload written to route-control.json to pause/resume or change the speed
/// of the currently running scheduled route.
struct DaemonRouteControlPayload: Codable, Equatable {
    let taskID: String
    let paused: Bool?
    let speedMultiplier: Double?
    let speedMps: Double?
    let stopOnArrival: Bool?
    let taskName: String?
    let timestamp: String

    static func pause(taskID: String, paused: Bool, timestamp: String) -> DaemonRouteControlPayload {
        DaemonRouteControlPayload(
            taskID: taskID,
            paused: paused,
            speedMultiplier: nil,
            speedMps: nil,
            stopOnArrival: nil,
            taskName: nil,
            timestamp: timestamp
        )
    }

    static func speed(
        taskID: String,
        speedMultiplier: Double,
        speedMps: Double,
        stopOnArrival: Bool,
        taskName: String,
        timestamp: String
    ) -> DaemonRouteControlPayload {
        DaemonRouteControlPayload(
            taskID: taskID,
            paused: nil,
            speedMultiplier: speedMultiplier,
            speedMps: speedMps,
            stopOnArrival: stopOnArrival,
            taskName: taskName,
            timestamp: timestamp
        )
    }
}

/// Command written to stop-route-signal for the daemon to consume.
enum DaemonStopRouteCommand: String {
    case stop
    case yield
}

/// Decoded daemon-heartbeat.json written by the resident scheduler.
struct DaemonHeartbeatFile: Decodable {
    let pid: Int?
    let protocolVersion: Int?
    let time: String?
}

struct DaemonHeartbeatInfoPayload: Equatable {
    let pid: Int?
    let protocolVersion: Int
    let timestamp: Date?
}

/// Active scheduled route as reported by schedule-state.json.
struct DaemonActiveRoute: Equatable {
    let taskID: String
    let taskName: String
    let startName: String
    let endName: String
    let travelMode: String?
    let startedAt: Date?
    let estimatedEndAt: Date?
    let progress: Double
    let speedMultiplier: Double
    let speedMps: Double
    let traveledDistance: Double?
    let totalDistance: Double?
    let stopOnArrival: Bool
    let isPaused: Bool
    let currentLatitude: Double?
    let currentLongitude: Double?

    var resolvedTravelMode: TravelMode {
        travelMode.flatMap(TravelMode.init(rawValue:)) ?? .driving
    }
}

/// Snapshot of schedule-state.json parsed by the manager.
struct DaemonStatusPayload {
    var lastRunAt: Date?
    var lastAction: String?
    var lastTaskName: String?
    var lastResult: String?
    var lastLatitude: Double?
    var lastLongitude: Double?
    var lastFiredByID: [String: Date]
    var activeRoute: DaemonActiveRoute?
}
