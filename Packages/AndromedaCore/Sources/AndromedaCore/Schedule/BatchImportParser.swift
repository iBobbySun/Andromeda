//
//  BatchImportParser.swift
//  AndromedaCore
//
//  Pure text parsing and validation for batch-importing scheduled tasks.
//  Errors are returned as strongly typed values; localized messages are
//  mapped in the app target.
//

import CoreLocation
import Foundation

public enum BatchImportIssueSeverity: Equatable {
    case error
    case warning
}

public enum BatchImportError: Equatable {
    case unknownTaskType(String)
    case missingColumns
    case invalidTime(String)
    case emptyRepeatRule
    case invalidDateFormat(String)
    case invalidDate(String)
    case invalidCalendarDate(String)
    case oneOffTimeInPast(dateText: String, hour: Int, minute: Int)
    case invalidRepeatRule(String)
    case invalidRepeatRuleOrWeekday(String)
    case locationColumnCount
    case routeColumnCount
    case stopColumnCount
    case locationEmpty
    case multipleFavoritesNamed(String)
    case locationNotFound(String)
    case startAndEndTooClose
    case invalidRouteEndpoints
    case invalidTravelMode(String)
    case invalidSpeedMultiplier(String)
    case invalidStopOnArrivalFlag(String)
}

public struct BatchImportIssue: Equatable {
    public let severity: BatchImportIssueSeverity
    public let error: BatchImportError

    public init(severity: BatchImportIssueSeverity, error: BatchImportError) {
        self.severity = severity
        self.error = error
    }
}

public struct BatchImportFavorite: Equatable {
    public let name: String
    public let latitude: Double
    public let longitude: Double

    public init(name: String, latitude: Double, longitude: Double) {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct BatchImportTask: Equatable {
    public var action: ScheduledAction
    /// nil means the caller should substitute a localized default name.
    public var name: String?
    public var hour: Int
    public var minute: Int
    public var repeatRule: ScheduleRepeatRule
    public var weekdays: [Int]
    public var oneOffDate: Date?
    public var latitude: Double
    public var longitude: Double
    public var routeStartName: String?
    public var routeStartLat: Double?
    public var routeStartLon: Double?
    public var routeEndName: String?
    public var routeEndLat: Double?
    public var routeEndLon: Double?
    public var routeTravelMode: TravelMode?
    public var routeSpeedMultiplier: Double?
    public var stopOnArrival: Bool

    public init(
        action: ScheduledAction,
        name: String?,
        hour: Int,
        minute: Int,
        repeatRule: ScheduleRepeatRule,
        weekdays: [Int],
        oneOffDate: Date?,
        latitude: Double = 0,
        longitude: Double = 0,
        routeStartName: String? = nil,
        routeStartLat: Double? = nil,
        routeStartLon: Double? = nil,
        routeEndName: String? = nil,
        routeEndLat: Double? = nil,
        routeEndLon: Double? = nil,
        routeTravelMode: TravelMode? = nil,
        routeSpeedMultiplier: Double? = nil,
        stopOnArrival: Bool = false
    ) {
        self.action = action
        self.name = name
        self.hour = hour
        self.minute = minute
        self.repeatRule = repeatRule
        self.weekdays = weekdays
        self.oneOffDate = oneOffDate
        self.latitude = latitude
        self.longitude = longitude
        self.routeStartName = routeStartName
        self.routeStartLat = routeStartLat
        self.routeStartLon = routeStartLon
        self.routeEndName = routeEndName
        self.routeEndLat = routeEndLat
        self.routeEndLon = routeEndLon
        self.routeTravelMode = routeTravelMode
        self.routeSpeedMultiplier = routeSpeedMultiplier
        self.stopOnArrival = stopOnArrival
    }
}

public struct ParsedBatchLine: Equatable {
    public let lineNumber: Int
    public let rawLine: String
    public let task: BatchImportTask?
    public let needsRouteCalculation: Bool
    public let issues: [BatchImportIssue]

    public var hasErrors: Bool {
        issues.contains { $0.severity == .error }
    }

    public var hasWarnings: Bool {
        issues.contains { $0.severity == .warning }
    }
}

public enum BatchImportParser {
    private static let endpointSeparators = ["-->", "->", "—>", "=>", "→"]

    // MARK: - Parse

    public static func parse(
        text: String,
        favorites: [BatchImportFavorite],
        defaultCRS: CoordinateSystem,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [ParsedBatchLine] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var results: [ParsedBatchLine] = []
        for (idx, line) in lines.enumerated() {
            let lineNumber = idx + 1
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("//") {
                continue
            }
            let parsed = parseLine(
                trimmed,
                lineNumber: lineNumber,
                favorites: favorites,
                defaultCRS: defaultCRS,
                now: now,
                calendar: calendar
            )
            results.append(parsed)
        }
        return results
    }

    private static func parseLine(
        _ line: String,
        lineNumber: Int,
        favorites: [BatchImportFavorite],
        defaultCRS: CoordinateSystem,
        now: Date,
        calendar: Calendar
    ) -> ParsedBatchLine {
        let fields = line
            .replacingOccurrences(of: "｜", with: "|")
            .split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        var issues: [BatchImportIssue] = []

        guard let actionField = fields.first, let action = parseAction(actionField) else {
            issues.append(BatchImportIssue(
                severity: .error,
                error: .unknownTaskType(fields.first ?? "")
            ))
            return ParsedBatchLine(
                lineNumber: lineNumber,
                rawLine: line,
                task: nil,
                needsRouteCalculation: false,
                issues: issues
            )
        }

        guard fields.count >= 3 else {
            issues.append(BatchImportIssue(severity: .error, error: .missingColumns))
            return ParsedBatchLine(
                lineNumber: lineNumber,
                rawLine: line,
                task: nil,
                needsRouteCalculation: false,
                issues: issues
            )
        }

        let timeResult = parseTime(fields[1])
        if let err = timeResult.error {
            issues.append(BatchImportIssue(severity: .error, error: err))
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
            issues.append(BatchImportIssue(severity: .error, error: err))
        }

        let repeatRule = repeatResult.rule ?? .daily
        let weekdays = repeatResult.weekdays ?? [2, 3, 4, 5, 6]
        let oneOffDate = repeatResult.oneOffDate

        var task = BatchImportTask(
            action: action,
            name: nil,
            hour: hour,
            minute: minute,
            repeatRule: repeatRule,
            weekdays: weekdays,
            oneOffDate: oneOffDate
        )

        switch action {
        case .setLocation:
            if fields.count < 4 || fields.count > 5 {
                issues.append(BatchImportIssue(severity: .error, error: .locationColumnCount))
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
                issues.append(BatchImportIssue(severity: .error, error: .routeColumnCount))
            } else {
                if let endpoints = splitRouteEndpoints(fields[3]) {
                    let startRes = resolvePlace(endpoints.start, favorites: favorites, defaultCRS: defaultCRS)
                    let endRes = resolvePlace(endpoints.end, favorites: favorites, defaultCRS: defaultCRS)
                    issues.append(contentsOf: startRes.issues)
                    issues.append(contentsOf: endRes.issues)

                    if let start = startRes.place, let end = endRes.place {
                        let dist = RouteInterpolator.distanceMeters(from: start.coordinate, to: end.coordinate)
                        if dist < 5.0 {
                            issues.append(BatchImportIssue(severity: .error, error: .startAndEndTooClose))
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
                    issues.append(BatchImportIssue(severity: .error, error: .invalidRouteEndpoints))
                }

                // Travel mode (optional, default driving)
                if fields.count >= 5 && !fields[4].isEmpty {
                    if let mode = parseTravelMode(fields[4]) {
                        task.routeTravelMode = mode
                    } else {
                        issues.append(BatchImportIssue(severity: .error, error: .invalidTravelMode(fields[4])))
                    }
                } else {
                    task.routeTravelMode = .driving
                }

                // Speed multiplier (optional, default 1.0)
                if fields.count >= 6 && !fields[5].isEmpty {
                    if let speed = parseSpeedMultiplier(fields[5]) {
                        task.routeSpeedMultiplier = speed
                    } else {
                        issues.append(BatchImportIssue(severity: .error, error: .invalidSpeedMultiplier(fields[5])))
                    }
                } else {
                    task.routeSpeedMultiplier = 1.0
                }

                // Stop on arrival (optional, default false)
                if fields.count >= 7 && !fields[6].isEmpty {
                    if let stopFlag = parseBoolFlag(fields[6]) {
                        task.stopOnArrival = stopFlag
                    } else {
                        issues.append(BatchImportIssue(severity: .error, error: .invalidStopOnArrivalFlag(fields[6])))
                    }
                } else {
                    task.stopOnArrival = false
                }

                // Task name (optional); nil lets the app substitute a localized default.
                let customName = fields.count >= 8 ? fields[7] : ""
                if !customName.isEmpty {
                    task.name = customName
                } else if let s = task.routeStartName, let e = task.routeEndName, !s.isEmpty, !e.isEmpty {
                    task.name = "\(s) → \(e)"
                } else {
                    task.name = nil
                }
            }

        case .stopSimulation:
            if fields.count < 3 || fields.count > 4 {
                issues.append(BatchImportIssue(severity: .error, error: .stopColumnCount))
            } else {
                let customName = fields.count >= 4 ? fields[3] : ""
                task.name = customName.isEmpty ? nil : customName
            }
        }

        let hasErrors = issues.contains { $0.severity == .error }
        let needsRouteCalculation = action == .simulateRoute && !hasErrors
        return ParsedBatchLine(
            lineNumber: lineNumber,
            rawLine: line,
            task: hasErrors ? nil : task,
            needsRouteCalculation: needsRouteCalculation,
            issues: issues
        )
    }

    // MARK: - Field parsers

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

    private static func parseTime(_ raw: String) -> (hour: Int?, minute: Int?, error: BatchImportError?) {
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
            return (nil, nil, .invalidTime(raw))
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
    ) -> (rule: ScheduleRepeatRule?, weekdays: [Int]?, oneOffDate: Date?, error: BatchImportError?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()

        guard !trimmed.isEmpty else {
            return (nil, nil, nil, .emptyRepeatRule)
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
                return (nil, nil, nil, .invalidDateFormat(raw))
            }
            var comps = DateComponents()
            comps.year = year
            comps.month = month
            comps.day = day
            comps.hour = hour
            comps.minute = minute
            comps.second = 0
            guard let date = calendar.date(from: comps) else {
                return (nil, nil, nil, .invalidDate(raw))
            }
            let check = calendar.dateComponents([.year, .month, .day], from: date)
            guard check.year == year && check.month == month && check.day == day else {
                return (nil, nil, nil, .invalidCalendarDate(raw))
            }
            if timeValid && date <= now {
                return (.once, [2, 3, 4, 5, 6], date, .oneOffTimeInPast(dateText: trimmed, hour: hour, minute: minute))
            }
            return (.once, [2, 3, 4, 5, 6], date, nil)
        }

        // Parse weekday list
        let separators = CharacterSet(charactersIn: ",，、/").union(.whitespaces)
        let tokens = trimmed.components(separatedBy: separators).filter { !$0.isEmpty }
        guard !tokens.isEmpty else {
            return (nil, nil, nil, .invalidRepeatRule(raw))
        }

        var weekdaySet = Set<Int>()
        for token in tokens {
            guard let day = parseWeekdayToken(token) else {
                return (nil, nil, nil, .invalidRepeatRuleOrWeekday(token))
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
        favorites: [BatchImportFavorite],
        defaultCRS: CoordinateSystem
    ) -> (place: (coordinate: CLLocationCoordinate2D, displayName: String)?, issues: [BatchImportIssue]) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (nil, [BatchImportIssue(severity: .error, error: .locationEmpty)])
        }

        // 1. Exact case-insensitive lookup in Favorites.
        let lowered = trimmed.lowercased()
        let matches = favorites.filter {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == lowered
        }
        if let first = matches.first {
            var issues: [BatchImportIssue] = []
            if matches.count > 1 {
                issues.append(BatchImportIssue(severity: .warning, error: .multipleFavoritesNamed(first.name)))
            }
            let coordinate = CLLocationCoordinate2D(latitude: first.latitude, longitude: first.longitude)
            return ((coordinate, first.name), issues)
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

        return (nil, [BatchImportIssue(severity: .error, error: .locationNotFound(trimmed))])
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
}
