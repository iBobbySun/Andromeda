//
//  ScheduledBatchImport.swift
//  Andromeda
//
//  Text template parsing, favorites/coordinate resolution, validation,
//  export, and sequential route calculation for batch-importing scheduled tasks.
//

import Foundation
import CoreLocation
import MapKit
import AndromedaCore

// MARK: - Models

struct FavoritePlaceRecord: Identifiable, Equatable {
    let id: String
    let name: String
    let latitude: Double
    let longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    static func loadAll() -> [FavoritePlaceRecord] {
        return FavoriteStore.shared.load().enumerated().map { index, place in
            return FavoritePlaceRecord(
                id: "\(index)_\(place.name)",
                name: place.name,
                latitude: place.latitude,
                longitude: place.longitude
            )
        }
    }
}

enum BatchImportMode: String, CaseIterable, Identifiable {
    case append
    case replace

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .append: return String(localized: "Append")
        case .replace: return String(localized: "Replace Existing")
        }
    }
}

enum BatchIssueSeverity: Equatable {
    case error
    case warning
}

struct BatchIssue: Identifiable, Equatable {
    let id = UUID()
    let severity: BatchIssueSeverity
    let message: String
}

struct BatchParsedItem: Identifiable {
    let id: UUID
    let lineNumber: Int
    let rawLine: String
    var draftTask: ScheduledLocation?
    var routeCoordinates: [CLLocationCoordinate2D]?
    var needsRouteCalculation: Bool
    var routeCalculated: Bool
    /// Syntax, location lookup, route parameter, and route calculation issues.
    var baseIssues: [BatchIssue]
    /// Conflict issues recomputed separately so toggling Append/Replace doesn't re-run MKDirections.
    var conflictIssues: [BatchIssue]

    var issues: [BatchIssue] {
        baseIssues + conflictIssues
    }

    var hasBaseErrors: Bool {
        baseIssues.contains { $0.severity == .error }
    }

    var hasErrors: Bool {
        issues.contains { $0.severity == .error }
    }

    var hasWarnings: Bool {
        issues.contains { $0.severity == .warning }
    }
}

struct BatchValidationResult {
    let items: [BatchParsedItem]

    var errorLineCount: Int {
        items.filter { $0.hasErrors }.count
    }

    var warningLineCount: Int {
        items.filter { !$0.hasErrors && $0.hasWarnings }.count
    }

    var validLineCount: Int {
        items.filter { !$0.hasErrors }.count
    }

    var canImport: Bool {
        guard !items.isEmpty, errorLineCount == 0 else { return false }
        return items.allSatisfy { item in
            guard item.draftTask != nil else { return false }
            if item.needsRouteCalculation {
                return item.routeCalculated && (item.routeCoordinates?.count ?? 0) >= 2
            }
            return true
        }
    }
}

// MARK: - Parser, Conflict Checker, Template & Exporter

extension BatchImportError {
    var localizedMessage: String {
        switch self {
        case .unknownTaskType(let action):
            return String(
                format: String(localized: "Unknown task type \"%@\". Use Location, Route, or Stop."),
                action
            )
        case .missingColumns:
            return String(localized: "Missing required columns. Expected at least: Type | Time | Repeat.")
        case .invalidTime(let raw):
            return String(
                format: String(localized: "Invalid time \"%@\". Use 24-hour HH:mm format."),
                raw
            )
        case .emptyRepeatRule:
            return String(localized: "Repeat rule cannot be empty.")
        case .invalidDateFormat(let raw):
            return String(
                format: String(localized: "Invalid date \"%@\". Use YYYY-MM-DD format."),
                raw
            )
        case .invalidDate(let raw):
            return String(
                format: String(localized: "Invalid date \"%@\"."),
                raw
            )
        case .invalidCalendarDate(let raw):
            return String(
                format: String(localized: "Invalid calendar date \"%@\"."),
                raw
            )
        case .oneOffTimeInPast(let dateText, let hour, let minute):
            return String(
                format: String(localized: "One-off time \"%@ %02d:%02d\" is in the past."),
                dateText,
                hour,
                minute
            )
        case .invalidRepeatRule(let raw):
            return String(
                format: String(localized: "Invalid repeat rule \"%@\"."),
                raw
            )
        case .invalidRepeatRuleOrWeekday(let token):
            return String(
                format: String(localized: "Invalid repeat rule or weekday \"%@\"."),
                token
            )
        case .locationColumnCount:
            return String(localized: "Location tasks require 4 or 5 columns: Location | Time | Repeat | Place | [Name].")
        case .routeColumnCount:
            return String(localized: "Route tasks require 4 to 8 columns: Route | Time | Repeat | Start -> End | [Mode] | [Speed] | [StopOnArrival] | [Name].")
        case .stopColumnCount:
            return String(localized: "Stop tasks require 3 or 4 columns: Stop | Time | Repeat | [Name].")
        case .locationEmpty:
            return String(localized: "Location cannot be empty.")
        case .multipleFavoritesNamed(let name):
            return String(
                format: String(localized: "Multiple favorites named \"%@\". Using the first match."),
                name
            )
        case .locationNotFound(let raw):
            return String(
                format: String(localized: "Location \"%@\" not found in Favorites and is not a valid coordinate."),
                raw
            )
        case .startAndEndTooClose:
            return String(localized: "Start and destination are identical or too close (< 5 m).")
        case .invalidRouteEndpoints:
            return String(localized: "Invalid route endpoints. Use \"Start -> End\" format.")
        case .invalidTravelMode(let raw):
            return String(
                format: String(localized: "Invalid travel mode \"%@\". Use Driving, Cycling, or Walking."),
                raw
            )
        case .invalidSpeedMultiplier(let raw):
            return String(
                format: String(localized: "Invalid speed multiplier \"%@\". Expected 0.1 to 10.0."),
                raw
            )
        case .invalidStopOnArrivalFlag(let raw):
            return String(
                format: String(localized: "Invalid stop-on-arrival flag \"%@\". Use Yes/No or True/False."),
                raw
            )
        }
    }
}

// MARK: - Parser, Conflict Checker, Template & Exporter

enum ScheduledBatchImporter {
    // MARK: Parse

    static func parse(
        text: String,
        favorites: [FavoritePlaceRecord],
        defaultCRS: CoordinateSystem,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [BatchParsedItem] {
        let coreFavorites = favorites.map {
            BatchImportFavorite(name: $0.name, latitude: $0.latitude, longitude: $0.longitude)
        }
        let parsedLines = BatchImportParser.parse(
            text: text,
            favorites: coreFavorites,
            defaultCRS: defaultCRS,
            now: now,
            calendar: calendar
        )
        return parsedLines.map { line in
            let id = UUID()
            let issues = line.issues.map { issue in
                BatchIssue(
                    severity: issue.severity == .error ? .error : .warning,
                    message: issue.error.localizedMessage
                )
            }
            let task = line.task.map { makeScheduledLocation(from: $0, id: id) }
            return BatchParsedItem(
                id: id,
                lineNumber: line.lineNumber,
                rawLine: line.rawLine,
                draftTask: line.hasErrors ? nil : task,
                routeCoordinates: nil,
                needsRouteCalculation: line.needsRouteCalculation,
                routeCalculated: false,
                baseIssues: issues,
                conflictIssues: []
            )
        }
    }

    private static func makeScheduledLocation(from parsed: BatchImportTask, id: UUID) -> ScheduledLocation {
        let name = parsed.name ?? defaultName(for: parsed.action)
        return ScheduledLocation(
            id: id,
            name: name,
            action: parsed.action,
            latitude: parsed.latitude,
            longitude: parsed.longitude,
            repeatRule: parsed.repeatRule,
            hour: parsed.hour,
            minute: parsed.minute,
            weekdays: parsed.weekdays,
            oneOffDate: parsed.oneOffDate,
            isEnabled: true,
            routeStartName: parsed.routeStartName,
            routeStartLat: parsed.routeStartLat,
            routeStartLon: parsed.routeStartLon,
            routeEndName: parsed.routeEndName,
            routeEndLat: parsed.routeEndLat,
            routeEndLon: parsed.routeEndLon,
            routeTravelMode: parsed.routeTravelMode?.rawValue,
            routeSpeedMultiplier: parsed.routeSpeedMultiplier,
            stopOnArrival: parsed.stopOnArrival
        )
    }

    private static func defaultName(for action: ScheduledAction) -> String {
        switch action {
        case .simulateRoute: return String(localized: "Scheduled Route")
        case .stopSimulation: return String(localized: "Stop Simulation")
        case .setLocation: return ""
        }
    }

    // MARK: Conflict checking

    static func applyConflictChecks(
        to items: [BatchParsedItem],
        existingTasks: [ScheduledLocation],
        mode: BatchImportMode,
        calendar: Calendar = .current
    ) -> [BatchParsedItem] {
        var updated = items
        for index in updated.indices {
            updated[index].conflictIssues = []
        }

        var eligibleTasks: [ScheduledLocation] = []
        var lineByTaskID: [UUID: Int] = [:]
        for item in updated {
            guard let task = item.draftTask,
                  !item.hasBaseErrors,
                  (!item.needsRouteCalculation || item.routeCalculated) else {
                continue
            }
            eligibleTasks.append(task)
            lineByTaskID[task.id] = item.lineNumber
        }

        for index in updated.indices {
            guard let task = updated[index].draftTask,
                  !updated[index].hasBaseErrors,
                  (!updated[index].needsRouteCalculation || updated[index].routeCalculated) else {
                continue
            }

            let batchConflicts = ScheduleConflictDetector.conflicts(
                for: task,
                against: eligibleTasks,
                calendar: calendar
            )
            for conflict in batchConflicts {
                if let otherLine = lineByTaskID[conflict.conflictingTask.id] {
                    updated[index].conflictIssues.append(BatchIssue(
                        severity: .error,
                        message: String(
                            format: String(localized: "Conflicts with line %lld: %@"),
                            otherLine,
                            conflict.summary
                        )
                    ))
                }
            }

            if mode == .append {
                let existingConflicts = ScheduleConflictDetector.conflicts(
                    for: task,
                    against: existingTasks,
                    calendar: calendar
                )
                for conflict in existingConflicts {
                    updated[index].conflictIssues.append(BatchIssue(
                        severity: .error,
                        message: String(
                            format: String(localized: "Conflicts with existing task: %@"),
                            conflict.summary
                        )
                    ))
                }
            }
        }

        return updated
    }

    // MARK: Template & export

    private enum ExportKeywords {
        static var usesChinese: Bool {
            (Bundle.main.preferredLocalizations.first ?? "").hasPrefix("zh")
        }

        static var location: String { usesChinese ? "定位" : "Location" }
        static var route: String { usesChinese ? "轨迹" : "Route" }
        static var stop: String { usesChinese ? "停止" : "Stop" }
        static var daily: String { usesChinese ? "每天" : "Daily" }
        static var weekdays: String { usesChinese ? "工作日" : "Weekdays" }
        static var weekends: String { usesChinese ? "周末" : "Weekends" }
        static var yes: String { usesChinese ? "是" : "Yes" }
        static var no: String { usesChinese ? "否" : "No" }
        static var homePlaceholder: String { usesChinese ? "家" : "Home" }
        static var workPlaceholder: String { usesChinese ? "公司" : "Work" }

        static func weekday(_ calendarWeekday: Int) -> String? {
            switch calendarWeekday {
            case 2: return usesChinese ? "周一" : "Mon"
            case 3: return usesChinese ? "周二" : "Tue"
            case 4: return usesChinese ? "周三" : "Wed"
            case 5: return usesChinese ? "周四" : "Thu"
            case 6: return usesChinese ? "周五" : "Fri"
            case 7: return usesChinese ? "周六" : "Sat"
            case 1: return usesChinese ? "周日" : "Sun"
            default: return nil
            }
        }
    }

    static func sampleTemplate(favorites: [FavoritePlaceRecord]) -> String {
        let pair = pickDistinctFavoritePair(from: favorites)
        let firstPlace = pair.first ?? ExportKeywords.homePlaceholder
        let secondPlace = pair.second ?? ExportKeywords.workPlaceholder

        var lines: [String] = [
            String(localized: "# One task per line, separated by |. Lines starting with # are comments."),
            String(localized: "# Types: Location / Route / Stop (supports Chinese & English keywords)"),
            String(localized: "# Repeat: Daily / Weekdays / Weekends / Mon,Wed,Fri / YYYY-MM-DD"),
            String(localized: "# Place: Favorite name, or lat,lon (optional prefix: wgs84: / gcj02: / bd09:)"),
            "#",
            String(localized: "# [Location] Location | Time | Repeat | Place | Name(optional)"),
            String(localized: "# [Route] Route | Time | Repeat | Start -> End | Mode | Speed | StopOnArrival | Name"),
            String(localized: "# [Stop] Stop | Time | Repeat | Name(optional)"),
            "#"
        ]
        if favorites.isEmpty {
            lines.append(String(localized: "# Saved Favorites: None (add favorites on the map or enter coordinates directly)"))
        } else {
            lines.append(String(
                format: String(localized: "# Saved Favorites (%lld) — use any name below in Place:"),
                favorites.count
            ))
            for fav in favorites {
                let safeName = fav.name
                    .replacingOccurrences(of: "\r\n", with: " ")
                    .replacingOccurrences(of: "\n", with: " ")
                    .replacingOccurrences(of: "\r", with: " ")
                    .trimmingCharacters(in: .whitespaces)
                lines.append(String(format: "# - %@ (%.5f, %.5f)", safeName, fav.latitude, fav.longitude))
            }
        }
        if pair.first == nil || pair.second == nil {
            lines.append(String(localized: "# Note: Add at least 2 Favorites first, or replace placeholder names below."))
        }
        lines.append("")
        lines.append(String(
            format: String(localized: "Route | 08:00 | Weekdays | %@ -> %@ | Driving | 1.0 | No | Morning Commute"),
            firstPlace,
            secondPlace
        ))
        lines.append(String(
            format: String(localized: "Location | 12:30 | Daily | %@ | Lunch Check-in"),
            secondPlace
        ))
        lines.append(String(localized: "Stop | 22:00 | Daily | Stop at Night"))
        return lines.joined(separator: "\n")
    }

    static func exportTasks(
        _ tasks: [ScheduledLocation],
        favorites: [FavoritePlaceRecord],
        calendar: Calendar = .current
    ) -> String {
        var lines: [String] = [
            String(localized: "# Exported scheduled tasks (disabled tasks are commented out).")
        ]

        let sorted = tasks.sorted { lhs, rhs in
            if lhs.hour != rhs.hour { return lhs.hour < rhs.hour }
            return lhs.minute < rhs.minute
        }

        for task in sorted {
            let line = formatTaskLine(task, favorites: favorites, calendar: calendar)
            if task.isEnabled {
                lines.append(line)
            } else {
                lines.append(String(format: String(localized: "# [Disabled] %@"), line))
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func formatTaskLine(
        _ task: ScheduledLocation,
        favorites: [FavoritePlaceRecord],
        calendar: Calendar
    ) -> String {
        let timeStr = String(format: "%02d:%02d", task.hour, task.minute)
        let repeatStr = formatRepeatRule(task, calendar: calendar)

        switch task.action {
        case .setLocation:
            let place = formatPlace(
                lat: task.latitude,
                lon: task.longitude,
                preferredName: task.name,
                favorites: favorites
            )
            return "\(ExportKeywords.location) | \(timeStr) | \(repeatStr) | \(place) | \(task.name)"

        case .simulateRoute:
            let startPlace = formatPlace(
                lat: task.routeStartLat ?? task.latitude,
                lon: task.routeStartLon ?? task.longitude,
                preferredName: task.routeStartName,
                favorites: favorites
            )
            let endPlace = formatPlace(
                lat: task.routeEndLat ?? task.latitude,
                lon: task.routeEndLon ?? task.longitude,
                preferredName: task.routeEndName,
                favorites: favorites
            )
            let modeStr = task.resolvedTravelMode.localizedName
            let speedStr = formatSpeedMultiplier(task.resolvedSpeedMultiplier)
            let stopStr = task.stopOnArrival ? ExportKeywords.yes : ExportKeywords.no
            return "\(ExportKeywords.route) | \(timeStr) | \(repeatStr) | \(startPlace) -> \(endPlace) | \(modeStr) | \(speedStr) | \(stopStr) | \(task.name)"

        case .stopSimulation:
            return "\(ExportKeywords.stop) | \(timeStr) | \(repeatStr) | \(task.name)"
        }
    }

    private static func formatRepeatRule(_ task: ScheduledLocation, calendar: Calendar) -> String {
        switch task.repeatRule {
        case .daily:
            return ExportKeywords.daily
        case .weekly:
            let sorted = Set(task.weekdays).sorted()
            if sorted == [2, 3, 4, 5, 6] {
                return ExportKeywords.weekdays
            }
            if sorted == [1, 7] {
                return ExportKeywords.weekends
            }
            let labels = sorted.compactMap { ExportKeywords.weekday($0) }
            return labels.joined(separator: ",")
        case .once:
            guard let date = task.oneOffDate else { return ExportKeywords.daily }
            let comps = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
        }
    }

    private static func formatSpeedMultiplier(_ speed: Double) -> String {
        if abs(speed - speed.rounded()) < 0.001 {
            return String(format: "%.1f", speed)
        }
        return String(format: "%.2f", speed).replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
    }

    private static func formatPlace(
        lat: Double,
        lon: Double,
        preferredName: String?,
        favorites: [FavoritePlaceRecord]
    ) -> String {
        let target = CLLocation(latitude: lat, longitude: lon)
        if let preferred = preferredName?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !preferred.isEmpty,
           let matched = favorites.first(where: { fav in
               fav.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == preferred &&
               target.distance(from: CLLocation(latitude: fav.latitude, longitude: fav.longitude)) < 5.0
           }) {
            return matched.name
        }
        if let nearest = favorites.first(where: { fav in
            target.distance(from: CLLocation(latitude: fav.latitude, longitude: fav.longitude)) < 5.0
        }) {
            return nearest.name
        }
        return String(format: "wgs84:%.6f,%.6f", lat, lon)
    }

    private static func pickDistinctFavoritePair(from favorites: [FavoritePlaceRecord]) -> (first: String?, second: String?) {
        guard let first = favorites.first else { return (nil, nil) }
        let firstLoc = CLLocation(latitude: first.latitude, longitude: first.longitude)
        let firstLower = first.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let second = favorites.dropFirst().first { candidate in
            candidate.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != firstLower &&
            firstLoc.distance(from: CLLocation(latitude: candidate.latitude, longitude: candidate.longitude)) >= 5.0
        }
        return (first.name, second?.name)
    }
}

// MARK: - Sequential Route Calculator

final class ScheduledBatchRouteCalculator {
    private var runToken: Int = 0
    private var activeDirections: MKDirections?

    func cancel() {
        runToken += 1
        activeDirections?.cancel()
        activeDirections = nil
    }

    func calculateRoutes(
        for items: [BatchParsedItem],
        onProgress: @escaping (Int, Int) -> Void,
        completion: @escaping ([BatchParsedItem]) -> Void
    ) {
        cancel()
        let token = runToken
        var updated = items
        let targetIndices = updated.indices.filter {
            updated[$0].needsRouteCalculation && !updated[$0].hasBaseErrors && updated[$0].draftTask != nil
        }

        guard !targetIndices.isEmpty else {
            DispatchQueue.main.async {
                completion(updated)
            }
            return
        }

        func step(_ position: Int) {
            guard token == self.runToken else { return }
            if position >= targetIndices.count {
                self.activeDirections = nil
                completion(updated)
                return
            }

            onProgress(position + 1, targetIndices.count)
            let itemIndex = targetIndices[position]
            guard var task = updated[itemIndex].draftTask,
                  let startLat = task.routeStartLat,
                  let startLon = task.routeStartLon,
                  let endLat = task.routeEndLat,
                  let endLon = task.routeEndLon else {
                step(position + 1)
                return
            }

            let startWgs = CLLocationCoordinate2D(latitude: startLat, longitude: startLon)
            let endWgs = CLLocationCoordinate2D(latitude: endLat, longitude: endLon)
            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: CoordTransform.wgs84ToMap(startWgs, mode: .current)))
            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: CoordTransform.wgs84ToMap(endWgs, mode: .current)))
            request.transportType = task.resolvedTravelMode.transportType
            request.requestsAlternateRoutes = false

            let directions = MKDirections(request: request)
            self.activeDirections = directions
            directions.calculate { [weak self] response, error in
                DispatchQueue.main.async {
                    guard let self = self, token == self.runToken else { return }
                    self.activeDirections = nil
                    if let error = error {
                        updated[itemIndex].routeCalculated = false
                        updated[itemIndex].routeCoordinates = nil
                        updated[itemIndex].baseIssues.append(BatchIssue(
                            severity: .error,
                            message: String(format: String(localized: "Route error: %@"), error.localizedDescription)
                        ))
                    } else if let route = response?.routes.first {
                        let count = route.polyline.pointCount
                        var mapCoords = [CLLocationCoordinate2D](repeating: CLLocationCoordinate2D(), count: count)
                        route.polyline.getCoordinates(&mapCoords, range: NSRange(location: 0, length: count))
                        let wgsCoords = mapCoords.map { CoordTransform.mapToWgs84($0, mode: .current) }
                        if wgsCoords.count >= 2 {
                            updated[itemIndex].routeCoordinates = wgsCoords
                            updated[itemIndex].routeCalculated = true
                            task.routeDistance = route.distance
                            let effectiveSpeed = SpeedModel.effectiveSpeed(mode: task.resolvedTravelMode, speedMultiplier: task.resolvedSpeedMultiplier)
                            task.routeDuration = max(route.distance / effectiveSpeed, 1.0)
                            updated[itemIndex].draftTask = task
                        } else {
                            updated[itemIndex].routeCalculated = false
                            updated[itemIndex].routeCoordinates = nil
                            updated[itemIndex].baseIssues.append(BatchIssue(
                                severity: .error,
                                message: String(localized: "No route found")
                            ))
                        }
                    } else {
                        updated[itemIndex].routeCalculated = false
                        updated[itemIndex].routeCoordinates = nil
                        updated[itemIndex].baseIssues.append(BatchIssue(
                            severity: .error,
                            message: String(localized: "No route found")
                        ))
                    }
                    step(position + 1)
                }
            }
        }

        DispatchQueue.main.async {
            step(0)
        }
    }
}
