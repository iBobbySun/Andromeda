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
        return BookMarkRetrieve().enumerated().compactMap { index, dict in
            guard let name = dict["name"] as? String,
                  let lat = dict["lat"] as? Double,
                  let lon = dict["long"] as? Double else {
                return nil
            }
            return FavoritePlaceRecord(
                id: "\(index)_\(name)",
                name: name,
                latitude: lat,
                longitude: lon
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

enum ScheduledBatchImporter {
    private static let endpointSeparators = ["-->", "->", "—>", "=>", "→"]

    // MARK: Parse

    static func parse(
        text: String,
        favorites: [FavoritePlaceRecord],
        defaultCRS: CoordinateSystem,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [BatchParsedItem] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var results: [BatchParsedItem] = []
        for (idx, line) in lines.enumerated() {
            let lineNumber = idx + 1
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("//") {
                continue
            }
            let item = parseLine(
                trimmed,
                lineNumber: lineNumber,
                favorites: favorites,
                defaultCRS: defaultCRS,
                now: now,
                calendar: calendar
            )
            results.append(item)
        }
        return results
    }

    private static func parseLine(
        _ line: String,
        lineNumber: Int,
        favorites: [FavoritePlaceRecord],
        defaultCRS: CoordinateSystem,
        now: Date,
        calendar: Calendar
    ) -> BatchParsedItem {
        let id = UUID()
        let fields = line
            .replacingOccurrences(of: "｜", with: "|")
            .split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        var issues: [BatchIssue] = []

        guard let actionField = fields.first, let action = parseAction(actionField) else {
            issues.append(BatchIssue(
                severity: .error,
                message: String(
                    format: String(localized: "Unknown task type \"%@\". Use Location, Route, or Stop."),
                    fields.first ?? ""
                )
            ))
            return BatchParsedItem(
                id: id,
                lineNumber: lineNumber,
                rawLine: line,
                draftTask: nil,
                routeCoordinates: nil,
                needsRouteCalculation: false,
                routeCalculated: false,
                baseIssues: issues,
                conflictIssues: []
            )
        }

        guard fields.count >= 3 else {
            issues.append(BatchIssue(
                severity: .error,
                message: String(localized: "Missing required columns. Expected at least: Type | Time | Repeat.")
            ))
            return BatchParsedItem(
                id: id,
                lineNumber: lineNumber,
                rawLine: line,
                draftTask: nil,
                routeCoordinates: nil,
                needsRouteCalculation: false,
                routeCalculated: false,
                baseIssues: issues,
                conflictIssues: []
            )
        }

        let timeResult = parseTime(fields[1])
        if let err = timeResult.error {
            issues.append(BatchIssue(severity: .error, message: err))
        }
        let hour = timeResult.hour ?? 8
        let minute = timeResult.minute ?? 0

        let repeatResult = parseRepeatRule(
            fields[2],
            hour: hour,
            minute: minute,
            timeValid: timeResult.error == nil,
            now: now,
            calendar: calendar
        )
        if let err = repeatResult.error {
            issues.append(BatchIssue(severity: .error, message: err))
        }

        let repeatRule = repeatResult.rule ?? .daily
        let weekdays = repeatResult.weekdays ?? [2, 3, 4, 5, 6]
        let oneOffDate = repeatResult.oneOffDate

        var task = ScheduledLocation(
            id: id,
            name: "",
            action: action,
            repeatRule: repeatRule,
            hour: hour,
            minute: minute,
            weekdays: weekdays,
            oneOffDate: oneOffDate,
            isEnabled: true
        )
        var needsRouteCalculation = false

        switch action {
        case .setLocation:
            if fields.count < 4 || fields.count > 5 {
                issues.append(BatchIssue(
                    severity: .error,
                    message: String(localized: "Location tasks require 4 or 5 columns: Location | Time | Repeat | Place | [Name].")
                ))
            } else {
                let placeResult = resolvePlace(fields[3], favorites: favorites, defaultCRS: defaultCRS)
                issues.append(contentsOf: placeResult.issues)
                if let resolved = placeResult.place {
                    task.latitude = resolved.coordinate.latitude
                    task.longitude = resolved.coordinate.longitude
                    let customName = fields.count >= 5 ? fields[4] : ""
                    task.name = customName.isEmpty ? resolved.displayName : customName
                } else {
                    task.name = (fields.count >= 5 && !fields[4].isEmpty) ? fields[4] : fields[3]
                }
            }

        case .simulateRoute:
            if fields.count < 4 || fields.count > 8 {
                issues.append(BatchIssue(
                    severity: .error,
                    message: String(localized: "Route tasks require 4 to 8 columns: Route | Time | Repeat | Start -> End | [Mode] | [Speed] | [StopOnArrival] | [Name].")
                ))
            } else {
                if let endpoints = splitRouteEndpoints(fields[3]) {
                    let startRes = resolvePlace(endpoints.start, favorites: favorites, defaultCRS: defaultCRS)
                    let endRes = resolvePlace(endpoints.end, favorites: favorites, defaultCRS: defaultCRS)
                    issues.append(contentsOf: startRes.issues)
                    issues.append(contentsOf: endRes.issues)

                    if let start = startRes.place, let end = endRes.place {
                        let dist = CLLocation(latitude: start.coordinate.latitude, longitude: start.coordinate.longitude)
                            .distance(from: CLLocation(latitude: end.coordinate.latitude, longitude: end.coordinate.longitude))
                        if dist < 5.0 {
                            issues.append(BatchIssue(
                                severity: .error,
                                message: String(localized: "Start and destination are identical or too close (< 5 m).")
                            ))
                        }
                        task.routeStartName = start.displayName
                        task.routeStartLat = start.coordinate.latitude
                        task.routeStartLon = start.coordinate.longitude
                        task.routeEndName = end.displayName
                        task.routeEndLat = end.coordinate.latitude
                        task.routeEndLon = end.coordinate.longitude
                        task.latitude = start.coordinate.latitude
                        task.longitude = start.coordinate.longitude
                    }
                } else {
                    issues.append(BatchIssue(
                        severity: .error,
                        message: String(localized: "Invalid route endpoints. Use \"Start -> End\" format.")
                    ))
                }

                // Travel mode (optional, default driving)
                if fields.count >= 5 && !fields[4].isEmpty {
                    if let mode = parseTravelMode(fields[4]) {
                        task.routeTravelMode = mode.rawValue
                    } else {
                        issues.append(BatchIssue(
                            severity: .error,
                            message: String(
                                format: String(localized: "Invalid travel mode \"%@\". Use Driving, Cycling, or Walking."),
                                fields[4]
                            )
                        ))
                    }
                } else {
                    task.routeTravelMode = TravelMode.driving.rawValue
                }

                // Speed multiplier (optional, default 1.0)
                if fields.count >= 6 && !fields[5].isEmpty {
                    if let speed = parseSpeedMultiplier(fields[5]) {
                        task.routeSpeedMultiplier = speed
                    } else {
                        issues.append(BatchIssue(
                            severity: .error,
                            message: String(
                                format: String(localized: "Invalid speed multiplier \"%@\". Expected 0.1 to 10.0."),
                                fields[5]
                            )
                        ))
                    }
                } else {
                    task.routeSpeedMultiplier = 1.0
                }

                // Stop on arrival (optional, default false)
                if fields.count >= 7 && !fields[6].isEmpty {
                    if let stopFlag = parseBoolFlag(fields[6]) {
                        task.stopOnArrival = stopFlag
                    } else {
                        issues.append(BatchIssue(
                            severity: .error,
                            message: String(
                                format: String(localized: "Invalid stop-on-arrival flag \"%@\". Use Yes/No or True/False."),
                                fields[6]
                            )
                        ))
                    }
                } else {
                    task.stopOnArrival = false
                }

                // Task name (optional)
                let customName = fields.count >= 8 ? fields[7] : ""
                if !customName.isEmpty {
                    task.name = customName
                } else if let s = task.routeStartName, let e = task.routeEndName, !s.isEmpty, !e.isEmpty {
                    task.name = "\(s) → \(e)"
                } else {
                    task.name = String(localized: "Scheduled Route")
                }

                needsRouteCalculation = !issues.contains { $0.severity == .error }
            }

        case .stopSimulation:
            if fields.count < 3 || fields.count > 4 {
                issues.append(BatchIssue(
                    severity: .error,
                    message: String(localized: "Stop tasks require 3 or 4 columns: Stop | Time | Repeat | [Name].")
                ))
            } else {
                let customName = fields.count >= 4 ? fields[3] : ""
                task.name = customName.isEmpty ? String(localized: "Stop Simulation") : customName
            }
        }

        let hasErrors = issues.contains { $0.severity == .error }
        return BatchParsedItem(
            id: id,
            lineNumber: lineNumber,
            rawLine: line,
            draftTask: hasErrors ? nil : task,
            routeCoordinates: nil,
            needsRouteCalculation: needsRouteCalculation,
            routeCalculated: false,
            baseIssues: issues,
            conflictIssues: []
        )
    }

    // MARK: Field parsers

    private static func parseAction(_ raw: String) -> ScheduledAction? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "定位", "定时定位", "location", "loc", "setlocation", "set_location", "set":
            return .setLocation
        case "轨迹", "定时轨迹", "路线", "route", "simulateroute", "simulate_route":
            return .simulateRoute
        case "停止", "停止模拟", "stop", "stopsimulation", "stop_simulation":
            return .stopSimulation
        default:
            return nil
        }
    }

    private static func parseTime(_ raw: String) -> (hour: Int?, minute: Int?, error: String?) {
        let normalized = raw
            .replacingOccurrences(of: "：", with: ":")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = normalized.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2,
              !parts[0].isEmpty, parts[0].count <= 2,
              parts[1].count == 2,
              isAsciiDigits(parts[0]),
              isAsciiDigits(parts[1]),
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              (0...23).contains(hour),
              (0...59).contains(minute) else {
            return (nil, nil, String(
                format: String(localized: "Invalid time \"%@\". Use 24-hour HH:mm format."),
                raw
            ))
        }
        return (hour, minute, nil)
    }

    private static func parseRepeatRule(
        _ raw: String,
        hour: Int,
        minute: Int,
        timeValid: Bool,
        now: Date,
        calendar: Calendar
    ) -> (rule: ScheduleRepeatRule?, weekdays: [Int]?, oneOffDate: Date?, error: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()

        guard !trimmed.isEmpty else {
            return (nil, nil, nil, String(localized: "Repeat rule cannot be empty."))
        }

        switch lower {
        case "每天", "每日", "daily", "everyday", "every day":
            return (.daily, [2, 3, 4, 5, 6], nil, nil)
        case "工作日", "weekdays", "weekday", "workday", "workdays":
            return (.weekly, [2, 3, 4, 5, 6], nil, nil)
        case "周末", "weekends", "weekend":
            return (.weekly, [1, 7], nil, nil)
        default:
            break
        }

        // Check single date YYYY-MM-DD or YYYY/MM/DD
        let dateParts = trimmed.split(whereSeparator: { $0 == "-" || $0 == "/" }).map(String.init)
        if dateParts.count == 3,
           dateParts[0].count == 4,
           dateParts.allSatisfy({ !$0.isEmpty && isAsciiDigits($0) }) {
            guard let year = Int(dateParts[0]),
                  let month = Int(dateParts[1]),
                  let day = Int(dateParts[2]),
                  (1...12).contains(month),
                  (1...31).contains(day) else {
                return (nil, nil, nil, String(
                    format: String(localized: "Invalid date \"%@\". Use YYYY-MM-DD format."),
                    raw
                ))
            }
            var comps = DateComponents()
            comps.year = year
            comps.month = month
            comps.day = day
            comps.hour = hour
            comps.minute = minute
            comps.second = 0
            guard let date = calendar.date(from: comps) else {
                return (nil, nil, nil, String(
                    format: String(localized: "Invalid date \"%@\"."),
                    raw
                ))
            }
            let check = calendar.dateComponents([.year, .month, .day], from: date)
            guard check.year == year && check.month == month && check.day == day else {
                return (nil, nil, nil, String(
                    format: String(localized: "Invalid calendar date \"%@\"."),
                    raw
                ))
            }
            if timeValid && date <= now {
                return (.once, [2, 3, 4, 5, 6], date, String(
                    format: String(localized: "One-off time \"%@ %02d:%02d\" is in the past."),
                    trimmed,
                    hour,
                    minute
                ))
            }
            return (.once, [2, 3, 4, 5, 6], date, nil)
        }

        // Parse weekday list
        let separators = CharacterSet(charactersIn: ",，、/").union(.whitespaces)
        let tokens = trimmed.components(separatedBy: separators).filter { !$0.isEmpty }
        guard !tokens.isEmpty else {
            return (nil, nil, nil, String(
                format: String(localized: "Invalid repeat rule \"%@\"."),
                raw
            ))
        }

        var weekdaySet = Set<Int>()
        for token in tokens {
            guard let day = parseWeekdayToken(token) else {
                return (nil, nil, nil, String(
                    format: String(localized: "Invalid repeat rule or weekday \"%@\"."),
                    token
                ))
            }
            weekdaySet.insert(day)
        }
        return (.weekly, weekdaySet.sorted(), nil, nil)
    }

    private static func parseWeekdayToken(_ token: String) -> Int? {
        switch token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "周一", "星期一", "礼拜一", "一", "mon", "monday", "1":
            return 2
        case "周二", "星期二", "礼拜二", "二", "tue", "tues", "tuesday", "2":
            return 3
        case "周三", "星期三", "礼拜三", "三", "wed", "wednesday", "3":
            return 4
        case "周四", "星期四", "礼拜四", "四", "thu", "thur", "thurs", "thursday", "4":
            return 5
        case "周五", "星期五", "礼拜五", "五", "fri", "friday", "5":
            return 6
        case "周六", "星期六", "礼拜六", "六", "sat", "saturday", "6":
            return 7
        case "周日", "周天", "星期日", "星期天", "礼拜日", "礼拜天", "日", "天", "sun", "sunday", "7":
            return 1
        default:
            return nil
        }
    }

    private static func parseTravelMode(_ raw: String) -> TravelMode? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "驾车", "开车", "汽车", "drive", "driving", "car":
            return .driving
        case "骑行", "单车", "自行车", "cycle", "cycling", "bike":
            return .cycling
        case "步行", "走路", "徒步", "walk", "walking":
            return .walking
        default:
            return nil
        }
    }

    private static func parseSpeedMultiplier(_ raw: String) -> Double? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasSuffix("x") || cleaned.hasSuffix("X") || cleaned.hasSuffix("倍") {
            cleaned.removeLast()
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(cleaned),
              value.isFinite,
              value >= 0.1,
              value <= 10.0 else {
            return nil
        }
        return value
    }

    private static func parseBoolFlag(_ raw: String) -> Bool? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "是", "停止", "停", "true", "yes", "y", "1", "stop":
            return true
        case "否", "停留", "留", "false", "no", "n", "0", "stay":
            return false
        default:
            return nil
        }
    }

    private static func splitRouteEndpoints(_ raw: String) -> (start: String, end: String)? {
        for sep in endpointSeparators {
            if raw.contains(sep) {
                let parts = raw.components(separatedBy: sep)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else {
                    return nil
                }
                return (parts[0], parts[1])
            }
        }
        return nil
    }

    private static func resolvePlace(
        _ raw: String,
        favorites: [FavoritePlaceRecord],
        defaultCRS: CoordinateSystem
    ) -> (place: (coordinate: CLLocationCoordinate2D, displayName: String)?, issues: [BatchIssue]) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (nil, [BatchIssue(
                severity: .error,
                message: String(localized: "Location cannot be empty.")
            )])
        }

        // 1. Exact case-insensitive lookup in Favorites.
        let lowered = trimmed.lowercased()
        let matches = favorites.filter {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == lowered
        }
        if let first = matches.first {
            var issues: [BatchIssue] = []
            if matches.count > 1 {
                issues.append(BatchIssue(
                    severity: .warning,
                    message: String(
                        format: String(localized: "Multiple favorites named \"%@\". Using the first match."),
                        first.name
                    )
                ))
            }
            return ((first.coordinate, first.name), issues)
        }

        // 2. Coordinate string with optional explicit CRS prefix.
        let normalized = trimmed.replacingOccurrences(of: "：", with: ":")
        var crs = defaultCRS
        var coordText = normalized
        if let colonIndex = normalized.firstIndex(of: ":") {
            let prefix = String(normalized[..<colonIndex]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let suffix = String(normalized[normalized.index(after: colonIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if let explicitCRS = parseCRSPrefix(prefix) {
                crs = explicitCRS
                coordText = suffix
            }
        }

        if let parsed = CoordTransform.parseCoordinateString(coordText) {
            let wgs = CoordTransform.toWgs84(
                CLLocationCoordinate2D(latitude: parsed.lat, longitude: parsed.lon),
                from: crs
            )
            let label = String(format: "%.5f, %.5f", wgs.latitude, wgs.longitude)
            return ((wgs, label), [])
        }

        return (nil, [BatchIssue(
            severity: .error,
            message: String(
                format: String(localized: "Location \"%@\" not found in Favorites and is not a valid coordinate."),
                trimmed
            )
        )])
    }

    private static func parseCRSPrefix(_ raw: String) -> CoordinateSystem? {
        switch raw {
        case "wgs84", "wgs-84", "wgs":
            return .wgs84
        case "gcj02", "gcj-02", "gcj":
            return .gcj02
        case "bd09", "bd-09", "bd":
            return .bd09
        default:
            return nil
        }
    }

    private static func isAsciiDigits(_ text: String) -> Bool {
        return text.unicodeScalars.allSatisfy { $0.value >= 48 && $0.value <= 57 }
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
                            let effectiveSpeed = max(task.resolvedTravelMode.speed * task.resolvedSpeedMultiplier, 0.1)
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
