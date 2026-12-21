//
//  ScheduledLocation.swift
//  Andromeda
//
//  Scheduled location and route tasks executed by a launchd daemon, so they
//  keep firing while the app is suspended or has been swiped away.
//

import Foundation
import CoreLocation
import Combine

// MARK: - Model

enum ScheduleRepeatRule: String, Codable, CaseIterable, Identifiable {
    case once
    case daily
    case weekly

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .once: return String(localized: "Once")
        case .daily: return String(localized: "Daily")
        case .weekly: return String(localized: "Weekly")
        }
    }
}

enum ScheduledAction: String, Codable, CaseIterable, Identifiable {
    case setLocation
    case simulateRoute
    case stopSimulation

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .setLocation: return String(localized: "Set Location")
        case .simulateRoute: return String(localized: "Scheduled Route")
        case .stopSimulation: return String(localized: "Stop Simulation")
        }
    }
}

struct ScheduledLocation: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var action: ScheduledAction = .setLocation
    /// Stored strictly in WGS-84.
    var latitude: Double = 0
    var longitude: Double = 0
    var altitude: Double = 0
    var repeatRule: ScheduleRepeatRule = .daily
    var hour: Int = 8
    var minute: Int = 0
    /// `Calendar` weekday numbers (1 = Sunday ... 7 = Saturday).
    var weekdays: [Int] = [2, 3, 4, 5, 6]
    /// Only used when `repeatRule == .once`.
    var oneOffDate: Date? = nil
    var isEnabled: Bool = true
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    // Scheduled route fields (stored strictly in WGS-84).
    var routeStartName: String? = nil
    var routeStartLat: Double? = nil
    var routeStartLon: Double? = nil
    var routeEndName: String? = nil
    var routeEndLat: Double? = nil
    var routeEndLon: Double? = nil
    var routeTravelMode: String? = nil
    var routeSpeedMultiplier: Double? = nil
    var routeDistance: Double? = nil
    var routeDuration: TimeInterval? = nil
    var stopOnArrival: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, name, action, latitude, longitude, altitude
        case repeatRule, hour, minute, weekdays, oneOffDate
        case isEnabled, createdAt, updatedAt
        case routeStartName, routeStartLat, routeStartLon
        case routeEndName, routeEndLat, routeEndLon
        case routeTravelMode, routeSpeedMultiplier
        case routeDistance, routeDuration, stopOnArrival
    }

    init(
        id: UUID = UUID(),
        name: String,
        action: ScheduledAction = .setLocation,
        latitude: Double = 0,
        longitude: Double = 0,
        altitude: Double = 0,
        repeatRule: ScheduleRepeatRule = .daily,
        hour: Int = 8,
        minute: Int = 0,
        weekdays: [Int] = [2, 3, 4, 5, 6],
        oneOffDate: Date? = nil,
        isEnabled: Bool = true,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        routeStartName: String? = nil,
        routeStartLat: Double? = nil,
        routeStartLon: Double? = nil,
        routeEndName: String? = nil,
        routeEndLat: Double? = nil,
        routeEndLon: Double? = nil,
        routeTravelMode: String? = nil,
        routeSpeedMultiplier: Double? = nil,
        routeDistance: Double? = nil,
        routeDuration: TimeInterval? = nil,
        stopOnArrival: Bool = false
    ) {
        self.id = id
        self.name = name
        self.action = action
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude
        self.repeatRule = repeatRule
        self.hour = hour
        self.minute = minute
        self.weekdays = weekdays
        self.oneOffDate = oneOffDate
        self.isEnabled = isEnabled
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.routeStartName = routeStartName
        self.routeStartLat = routeStartLat
        self.routeStartLon = routeStartLon
        self.routeEndName = routeEndName
        self.routeEndLat = routeEndLat
        self.routeEndLon = routeEndLon
        self.routeTravelMode = routeTravelMode
        self.routeSpeedMultiplier = routeSpeedMultiplier
        self.routeDistance = routeDistance
        self.routeDuration = routeDuration
        self.stopOnArrival = stopOnArrival
    }

    /// Custom decoder keeps backwards compatibility with legacy `scheduled_locations.json`
    /// entries written before scheduled route fields existed.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)
        action = try container.decodeIfPresent(ScheduledAction.self, forKey: .action) ?? .setLocation
        latitude = try container.decodeIfPresent(Double.self, forKey: .latitude) ?? 0
        longitude = try container.decodeIfPresent(Double.self, forKey: .longitude) ?? 0
        altitude = try container.decodeIfPresent(Double.self, forKey: .altitude) ?? 0
        repeatRule = try container.decodeIfPresent(ScheduleRepeatRule.self, forKey: .repeatRule) ?? .daily
        hour = try container.decodeIfPresent(Int.self, forKey: .hour) ?? 8
        minute = try container.decodeIfPresent(Int.self, forKey: .minute) ?? 0
        weekdays = try container.decodeIfPresent([Int].self, forKey: .weekdays) ?? [2, 3, 4, 5, 6]
        oneOffDate = try container.decodeIfPresent(Date.self, forKey: .oneOffDate)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()

        routeStartName = try container.decodeIfPresent(String.self, forKey: .routeStartName)
        routeStartLat = try container.decodeIfPresent(Double.self, forKey: .routeStartLat)
        routeStartLon = try container.decodeIfPresent(Double.self, forKey: .routeStartLon)
        routeEndName = try container.decodeIfPresent(String.self, forKey: .routeEndName)
        routeEndLat = try container.decodeIfPresent(Double.self, forKey: .routeEndLat)
        routeEndLon = try container.decodeIfPresent(Double.self, forKey: .routeEndLon)
        routeTravelMode = try container.decodeIfPresent(String.self, forKey: .routeTravelMode)
        routeSpeedMultiplier = try container.decodeIfPresent(Double.self, forKey: .routeSpeedMultiplier)
        routeDistance = try container.decodeIfPresent(Double.self, forKey: .routeDistance)
        routeDuration = try container.decodeIfPresent(TimeInterval.self, forKey: .routeDuration)
        stopOnArrival = try container.decodeIfPresent(Bool.self, forKey: .stopOnArrival) ?? false
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var resolvedTravelMode: TravelMode {
        routeTravelMode.flatMap(TravelMode.init(rawValue:)) ?? .driving
    }

    var resolvedSpeedMultiplier: Double {
        min(max(routeSpeedMultiplier ?? 1.0, 0.1), 10.0)
    }

    var effectiveSpeedMps: Double {
        max(resolvedTravelMode.speed * resolvedSpeedMultiplier, 0.1)
    }

    var effectiveDurationSeconds: TimeInterval {
        guard action == .simulateRoute else { return 0 }
        let fallback = (routeDistance ?? 0) / effectiveSpeedMps
        return max(routeDuration ?? fallback, 1.0)
    }

    var routeRelativeFilePath: String {
        "scheduled_routes/\(id.uuidString).json"
    }

    var routeSummaryText: String {
        let start = (routeStartName?.isEmpty == false ? routeStartName : nil) ?? String(localized: "Start")
        let end = (routeEndName?.isEmpty == false ? routeEndName : nil) ?? String(localized: "Destination")
        return "\(start) → \(end)"
    }

    var formattedRouteDistance: String {
        Self.formatDistance(routeDistance ?? 0)
    }

    var formattedRouteDuration: String {
        Self.formatDuration(effectiveDurationSeconds)
    }

    static func formatDistance(_ meters: Double) -> String {
        if meters >= 1000 {
            return String(format: "%.1f km", meters / 1000.0)
        }
        return String(format: "%.0f m", meters)
    }

    static func formatDuration(_ seconds: TimeInterval) -> String {
        let clamped = max(Int(seconds.rounded()), 1)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            if minutes > 0 {
                return String(format: String(localized: "%lldh %lldm"), hours, minutes)
            }
            return String(format: String(localized: "%lldh"), hours)
        }
        if minutes > 0 {
            return String(format: String(localized: "%lld min"), minutes)
        }
        return String(format: String(localized: "%lld s"), secs)
    }

    func arrivalTimeText(calendar: Calendar = .current) -> String? {
        guard action == .simulateRoute else { return nil }
        let start: Date
        if repeatRule == .once, let date = oneOffDate {
            start = date
        } else {
            start = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
        }
        let end = start.addingTimeInterval(effectiveDurationSeconds)
        let endComps = calendar.dateComponents([.hour, .minute], from: end)
        let endText = String(format: "%02d:%02d", endComps.hour ?? 0, endComps.minute ?? 0)
        let dayDiff = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: start),
            to: calendar.startOfDay(for: end)
        ).day ?? 0
        if dayDiff > 0 {
            return String(format: String(localized: "%@ (+%lldd)"), endText, dayDiff)
        }
        return endText
    }

    var timeRangeText: String {
        guard action == .simulateRoute, let arrival = arrivalTimeText() else {
            return timeText
        }
        return "\(timeText) → \(arrival)"
    }
}

// MARK: - Date helpers (mirrors the daemon's scheduling math)

extension ScheduledLocation {
    static let catchUpWindow: TimeInterval = 12 * 60 * 60

    /// Most recent occurrence that is already due at `now`.
    func mostRecentCandidate(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        let effectiveNow = now

        switch repeatRule {
        case .once:
            guard let date = oneOffDate, date <= effectiveNow else { return nil }
            return date
        case .daily:
            for offset in 0...1 {
                guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
                var components = calendar.dateComponents([.year, .month, .day], from: day)
                components.hour = hour
                components.minute = minute
                components.second = 0
                if let candidate = calendar.date(from: components), candidate <= effectiveNow {
                    return candidate
                }
            }
            return nil
        case .weekly:
            guard !weekdays.isEmpty else { return nil }
            for offset in 0...7 {
                guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
                var components = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
                guard let weekday = components.weekday, weekdays.contains(weekday) else { continue }
                components.hour = hour
                components.minute = minute
                components.second = 0
                if let candidate = calendar.date(from: components), candidate <= effectiveNow {
                    return candidate
                }
            }
            return nil
        }
    }

    /// Next occurrence strictly in the future, used for display.
    func nextFireDate(after now: Date = Date(), calendar: Calendar = .current) -> Date? {
        switch repeatRule {
        case .once:
            guard let date = oneOffDate, date > now else { return nil }
            return date
        case .daily:
            for offset in 0...1 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
                var components = calendar.dateComponents([.year, .month, .day], from: day)
                components.hour = hour
                components.minute = minute
                components.second = 0
                if let candidate = calendar.date(from: components), candidate > now {
                    return candidate
                }
            }
            return nil
        case .weekly:
            guard !weekdays.isEmpty else { return nil }
            for offset in 0...7 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
                var components = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
                guard let weekday = components.weekday, weekdays.contains(weekday) else { continue }
                components.hour = hour
                components.minute = minute
                components.second = 0
                if let candidate = calendar.date(from: components), candidate > now {
                    return candidate
                }
            }
            return nil
        }
    }

    var timeText: String {
        String(format: "%02d:%02d", hour, minute)
    }

    var weekdayText: String {
        let symbols = Calendar.current.shortWeekdaySymbols
        let sorted = weekdays.sorted()
        return sorted.compactMap { weekday -> String? in
            guard weekday >= 1 && weekday <= symbols.count else { return nil }
            return symbols[weekday - 1]
        }.joined(separator: " ")
    }

    var repeatDescription: String {
        let window = timeRangeText
        switch repeatRule {
        case .once:
            guard let date = oneOffDate else { return String(localized: "Once") }
            if action == .simulateRoute, let arrival = arrivalTimeText() {
                return String(
                    format: String(localized: "Once: %@ → %@"),
                    ScheduledLocation.dateTimeFormatter.string(from: date),
                    arrival
                )
            }
            return String(
                format: String(localized: "Once: %@"),
                ScheduledLocation.dateTimeFormatter.string(from: date)
            )
        case .daily:
            return String(format: String(localized: "Daily at %@"), window)
        case .weekly:
            return String(format: String(localized: "Weekly: %@ at %@"), weekdayText, window)
        }
    }

    var coordinateText: String {
        String(format: "%.5f, %.5f", latitude, longitude)
    }

    static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }()
}

// MARK: - Conflict Detection

struct ScheduleConflict: Identifiable, Equatable {
    let id: UUID
    let conflictingTask: ScheduledLocation
    let summary: String
}

enum ScheduleConflictDetector {
    private static let daySeconds: Double = 86_400
    private static let weekSeconds: Double = 7 * 86_400

    static func conflicts(
        for candidate: ScheduledLocation,
        against existing: [ScheduledLocation],
        calendar: Calendar = .current
    ) -> [ScheduleConflict] {
        guard candidate.isEnabled else { return [] }
        if candidate.repeatRule == .weekly && candidate.weekdays.isEmpty { return [] }
        if candidate.repeatRule == .once && candidate.oneOffDate == nil { return [] }

        var results: [ScheduleConflict] = []
        for other in existing where other.id != candidate.id && other.isEnabled {
            if other.repeatRule == .weekly && other.weekdays.isEmpty { continue }
            if other.repeatRule == .once && other.oneOffDate == nil { continue }

            if tasksOverlap(candidate, other, calendar: calendar) {
                let summary = String(
                    format: String(localized: "%@ (%@)"),
                    other.name,
                    other.repeatDescription
                )
                results.append(ScheduleConflict(id: other.id, conflictingTask: other, summary: summary))
            }
        }
        return results
    }

    static func hasConflict(
        task: ScheduledLocation,
        in allTasks: [ScheduledLocation],
        calendar: Calendar = .current
    ) -> Bool {
        return !conflicts(for: task, against: allTasks, calendar: calendar).isEmpty
    }

    /// Finds the next conflict-free start time strictly after the conflicting task's end.
    static func suggestedNextStart(
        for candidate: ScheduledLocation,
        against existing: [ScheduledLocation],
        calendar: Calendar = .current
    ) -> (hour: Int, minute: Int, oneOffDate: Date?)? {
        guard candidate.isEnabled else {
            return (candidate.hour, candidate.minute, candidate.oneOffDate)
        }

        if candidate.repeatRule == .once {
            guard let initialDate = candidate.oneOffDate else { return nil }
            let initialMinute = floorToMinute(initialDate, calendar: calendar)
            let limit = initialMinute.addingTimeInterval(weekSeconds)
            var probe = candidate
            var currentDate = initialMinute

            var steps = 0
            while currentDate <= limit && steps < 10_080 {
                probe.oneOffDate = currentDate
                let comps = calendar.dateComponents([.hour, .minute], from: currentDate)
                probe.hour = comps.hour ?? probe.hour
                probe.minute = comps.minute ?? probe.minute

                let found = conflicts(for: probe, against: existing, calendar: calendar)
                if found.isEmpty {
                    return (probe.hour, probe.minute, currentDate)
                }

                if let maxEnd = latestConflictingEnd(for: probe, conflicts: found, calendar: calendar) {
                    let next = ceilToNextMinute(after: maxEnd, calendar: calendar)
                    currentDate = next > currentDate ? next : currentDate.addingTimeInterval(60)
                } else {
                    currentDate = currentDate.addingTimeInterval(60)
                }
                steps += 1
            }
            return nil
        }

        // Recurring (.daily / .weekly)
        let startMinute = ((candidate.hour * 60 + candidate.minute) % 1440 + 1440) % 1440
        var minuteOfDay = startMinute
        var visited = Set<Int>()
        var probe = candidate

        while !visited.contains(minuteOfDay) && visited.count < 1440 {
            visited.insert(minuteOfDay)
            probe.hour = minuteOfDay / 60
            probe.minute = minuteOfDay % 60

            let found = conflicts(for: probe, against: existing, calendar: calendar)
            if found.isEmpty {
                return (probe.hour, probe.minute, nil)
            }

            if let jumpMinutes = suggestedRecurringJumpMinutes(for: probe, conflicts: found, calendar: calendar),
               jumpMinutes > 0 {
                minuteOfDay = (minuteOfDay + jumpMinutes) % 1440
            } else {
                minuteOfDay = (minuteOfDay + 1) % 1440
            }
        }
        return nil
    }

    // MARK: - Overlap internals

    private static func tasksOverlap(
        _ a: ScheduledLocation,
        _ b: ScheduledLocation,
        calendar: Calendar
    ) -> Bool {
        switch (a.repeatRule, b.repeatRule) {
        case (.once, .once):
            guard let dateA = a.oneOffDate, let dateB = b.oneOffDate else { return false }
            let startA = normalizedOneOffStart(dateA, calendar: calendar)
            let startB = normalizedOneOffStart(dateB, calendar: calendar)
            return intervalsOverlap(
                startA, startA.addingTimeInterval(a.effectiveDurationSeconds),
                startB, startB.addingTimeInterval(b.effectiveDurationSeconds)
            )

        case (.once, _):
            return oneOffOverlapsRecurring(oneOff: a, recurring: b, calendar: calendar)

        case (_, .once):
            return oneOffOverlapsRecurring(oneOff: b, recurring: a, calendar: calendar)

        default:
            return recurringOverlapsRecurring(a, b)
        }
    }

    private static func intervalsOverlap(
        _ s1: TimeInterval, _ e1: TimeInterval,
        _ s2: TimeInterval, _ e2: TimeInterval
    ) -> Bool {
        return s1 <= e2 && s2 <= e1
    }

    private static func intervalsOverlap(
        _ s1: Date, _ e1: Date,
        _ s2: Date, _ e2: Date
    ) -> Bool {
        return s1 <= e2 && s2 <= e1
    }

    private static func normalizedOneOffStart(_ date: Date, calendar: Calendar) -> Date {
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return calendar.date(from: comps) ?? date
    }

    private static func weeklyActiveDays(for task: ScheduledLocation) -> [Int] {
        switch task.repeatRule {
        case .daily: return Array(1...7)
        case .weekly: return Array(Set(task.weekdays.filter { (1...7).contains($0) })).sorted()
        case .once: return []
        }
    }

    private static func recurringIntervalsInWeek(for task: ScheduledLocation) -> [(start: TimeInterval, end: TimeInterval)] {
        let days = weeklyActiveDays(for: task)
        let duration = task.effectiveDurationSeconds
        let baseSeconds = Double(task.hour * 3600 + task.minute * 60)
        return days.map { weekday in
            let start = Double(weekday - 1) * daySeconds + baseSeconds
            return (start, start + duration)
        }
    }

    private static func recurringOverlapsRecurring(
        _ a: ScheduledLocation,
        _ b: ScheduledLocation
    ) -> Bool {
        let intervalsA = recurringIntervalsInWeek(for: a)
        let intervalsB = recurringIntervalsInWeek(for: b)
        let shifts: [TimeInterval] = [-weekSeconds, 0, weekSeconds]

        for ia in intervalsA {
            for ib in intervalsB {
                for shift in shifts {
                    if intervalsOverlap(ia.start, ia.end, ib.start + shift, ib.end + shift) {
                        return true
                    }
                }
            }
        }
        return false
    }

    private static func oneOffOverlapsRecurring(
        oneOff: ScheduledLocation,
        recurring: ScheduledLocation,
        calendar: Calendar
    ) -> Bool {
        guard let rawDate = oneOff.oneOffDate else { return false }
        let startOnce = normalizedOneOffStart(rawDate, calendar: calendar)
        let endOnce = startOnce.addingTimeInterval(oneOff.effectiveDurationSeconds)
        let days = Set(weeklyActiveDays(for: recurring))
        guard !days.isEmpty else { return false }

        let extraDays = Int(ceil(oneOff.effectiveDurationSeconds / daySeconds)) + 1
        for offset in -1...extraDays {
            guard let day = calendar.date(byAdding: .day, value: offset, to: startOnce) else { continue }
            var comps = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
            guard let weekday = comps.weekday, days.contains(weekday) else { continue }
            comps.hour = recurring.hour
            comps.minute = recurring.minute
            comps.second = 0
            guard let recStart = calendar.date(from: comps) else { continue }
            let recEnd = recStart.addingTimeInterval(recurring.effectiveDurationSeconds)
            if intervalsOverlap(startOnce, endOnce, recStart, recEnd) {
                return true
            }
        }
        return false
    }

    private static func latestConflictingEnd(
        for probe: ScheduledLocation,
        conflicts: [ScheduleConflict],
        calendar: Calendar
    ) -> Date? {
        guard let rawDate = probe.oneOffDate else { return nil }
        let startOnce = normalizedOneOffStart(rawDate, calendar: calendar)
        let endOnce = startOnce.addingTimeInterval(probe.effectiveDurationSeconds)
        var maxEnd: Date? = nil

        for conflict in conflicts {
            let other = conflict.conflictingTask
            if other.repeatRule == .once, let otherDate = other.oneOffDate {
                let s = normalizedOneOffStart(otherDate, calendar: calendar)
                let e = s.addingTimeInterval(other.effectiveDurationSeconds)
                if intervalsOverlap(startOnce, endOnce, s, e) {
                    if maxEnd == nil || e > maxEnd! { maxEnd = e }
                }
            } else {
                let days = Set(weeklyActiveDays(for: other))
                let extraDays = Int(ceil(probe.effectiveDurationSeconds / daySeconds)) + 1
                for offset in -1...extraDays {
                    guard let day = calendar.date(byAdding: .day, value: offset, to: startOnce) else { continue }
                    var comps = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
                    guard let weekday = comps.weekday, days.contains(weekday) else { continue }
                    comps.hour = other.hour
                    comps.minute = other.minute
                    comps.second = 0
                    guard let recStart = calendar.date(from: comps) else { continue }
                    let recEnd = recStart.addingTimeInterval(other.effectiveDurationSeconds)
                    if intervalsOverlap(startOnce, endOnce, recStart, recEnd) {
                        if maxEnd == nil || recEnd > maxEnd! { maxEnd = recEnd }
                    }
                }
            }
        }
        return maxEnd
    }

    private static func suggestedRecurringJumpMinutes(
        for probe: ScheduledLocation,
        conflicts: [ScheduleConflict],
        calendar: Calendar
    ) -> Int? {
        let probeIntervals = recurringIntervalsInWeek(for: probe)
        var maxJumpSeconds: TimeInterval = 0

        for conflict in conflicts {
            let other = conflict.conflictingTask
            if other.repeatRule == .once, let otherDate = other.oneOffDate {
                let s = normalizedOneOffStart(otherDate, calendar: calendar)
                let e = s.addingTimeInterval(other.effectiveDurationSeconds)
                let days = Set(weeklyActiveDays(for: probe))
                let extraDays = Int(ceil(other.effectiveDurationSeconds / daySeconds)) + 1
                for offset in -1...extraDays {
                    guard let day = calendar.date(byAdding: .day, value: offset, to: s) else { continue }
                    var comps = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
                    guard let weekday = comps.weekday, days.contains(weekday) else { continue }
                    comps.hour = probe.hour
                    comps.minute = probe.minute
                    comps.second = 0
                    guard let ps = calendar.date(from: comps) else { continue }
                    let pe = ps.addingTimeInterval(probe.effectiveDurationSeconds)
                    if intervalsOverlap(ps, pe, s, e) {
                        let jump = e.timeIntervalSince(ps)
                        if jump > maxJumpSeconds { maxJumpSeconds = jump }
                    }
                }
            } else {
                let otherIntervals = recurringIntervalsInWeek(for: other)
                let shifts: [TimeInterval] = [-weekSeconds, 0, weekSeconds]
                for ia in probeIntervals {
                    for ib in otherIntervals {
                        for shift in shifts {
                            let sb = ib.start + shift
                            let eb = ib.end + shift
                            if intervalsOverlap(ia.start, ia.end, sb, eb) {
                                let jump = eb - ia.start
                                if jump > maxJumpSeconds { maxJumpSeconds = jump }
                            }
                        }
                    }
                }
            }
        }
        guard maxJumpSeconds >= 0 else { return nil }
        return Int(floor(maxJumpSeconds / 60.0)) + 1
    }

    private static func floorToMinute(_ date: Date, calendar: Calendar) -> Date {
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return calendar.date(from: comps) ?? date
    }

    private static func ceilToNextMinute(after date: Date, calendar: Calendar) -> Date {
        let floored = floorToMinute(date, calendar: calendar)
        return floored.addingTimeInterval(60)
    }
}

// MARK: - Daemon payload

/// Wire format understood by `GeraniumRootHelper schedulefire`.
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

// MARK: - Manager

final class ScheduledLocationManager: ObservableObject {
    static let shared = ScheduledLocationManager()

    static let daemonLabel = "com.son3ra1n.andromeda.scheduler"
    static let requiredDaemonProtocolVersion = 4

    /// The App Group container is the one filesystem location shared by the
    /// app sandbox and the launchd daemon (important on RootHide, where the
    /// jailbreak and app filesystem views differ).
    static var daemonDirectory: String {
        AppGroupPaths.daemonDirectory
    }
    static var schedulesPath: String { daemonDirectory + "/schedules.json" }
    static var statePath: String { daemonDirectory + "/schedule-state.json" }
    static var heartbeatPath: String { daemonDirectory + "/app-heartbeat" }
    static var daemonLogPath: String { daemonDirectory + "/daemon.log" }
    static var daemonHeartbeatPath: String { daemonDirectory + "/daemon-heartbeat.json" }
    static var routesDirectory: String { daemonDirectory + "/scheduled_routes" }
    static var stopRouteSignalPath: String { daemonDirectory + "/stop-route-signal" }
    static var routeControlPath: String { daemonDirectory + "/route-control.json" }

    struct DaemonHeartbeatInfo: Equatable {
        let pid: Int?
        let protocolVersion: Int
        let timestamp: Date?
    }

    struct ActiveDaemonRoute: Equatable {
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

    struct DaemonStatus {
        var lastRunAt: Date?
        var lastAction: String?
        var lastTaskName: String?
        var lastResult: String?
        var lastLatitude: Double?
        var lastLongitude: Double?
        var lastFiredByID: [String: Date]
        var activeRoute: ActiveDaemonRoute?
    }

    struct CatchUp {
        let task: ScheduledLocation
        let candidate: Date
    }

    @Published private(set) var tasks: [ScheduledLocation] = []
    @Published private(set) var daemonStatus: DaemonStatus? = nil
    @Published private(set) var daemonInstalled: Bool = false
    @Published private(set) var daemonHeartbeatFresh: Bool = false
    @Published private(set) var daemonHeartbeatInfo: DaemonHeartbeatInfo? = nil
    @Published private(set) var lastSyncMessage: String = ""
    @Published private(set) var isSyncing: Bool = false
    @Published private(set) var diagnosticTail: String = ""

    var isDaemonReady: Bool { daemonHeartbeatFresh || daemonInstalled }

    var enabledTaskCount: Int {
        tasks.filter { $0.isEnabled }.count
    }

    func isTaskRunning(_ taskID: UUID) -> Bool {
        guard let active = daemonStatus?.activeRoute else { return false }
        return active.taskID == taskID.uuidString
    }

    /// True when the background daemon is actively replaying a scheduled route
    /// or holding a simulated location (e.g. after a single-point schedule or
    /// after finishing a route with `stopOnArrival == false`).
    var isDaemonHoldingSimulation: Bool {
        if daemonStatus?.activeRoute != nil {
            return true
        }
        guard let status = daemonStatus,
              let lastAction = status.lastAction,
              (lastAction == "setLocation" || lastAction == "simulateRoute"),
              let lastRunAt = status.lastRunAt else {
            return false
        }
        let bootTime = Date(timeIntervalSinceNow: -ProcessInfo.processInfo.systemUptime)
        if lastRunAt < bootTime {
            return false
        }
        if let localStop = lastLocalStopAt, localStop >= lastRunAt {
            return false
        }
        return true
    }

    var lastDaemonSimulatedCoordinate: CLLocationCoordinate2D? {
        if let active = daemonStatus?.activeRoute,
           let lat = active.currentLatitude,
           let lon = active.currentLongitude {
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        if isDaemonHoldingSimulation,
           let lat = daemonStatus?.lastLatitude,
           let lon = daemonStatus?.lastLongitude {
            return CLLocationCoordinate2D(latitude: lat, longitude: lon)
        }
        return nil
    }

    private let store: JSONFileStore<[ScheduledLocation]>
    private let catchUpDefaultsKey = "scheduledLocationCaughtUpByID"
    private let fingerprintDefaultsKey = "scheduledDaemonFingerprint"
    private let installedDefaultsKey = "scheduledDaemonInstalled"
    private let lastLocalStopDefaultsKey = "scheduledDaemonLastLocalStopAt"
    private let syncQueue = DispatchQueue(label: "com.son3ra1n.andromeda.schedule.sync")
    private var heartbeatTimer: Timer?
    private var pendingStopTaskID: String? = nil
    private var pendingStopAt: Date? = nil
    private var lastLocalStopAt: Date? = nil
    private var pendingSpeedOverride: (taskID: String, speedMultiplier: Double, speedMps: Double, estimatedEndAt: Date?, until: Date)? = nil
    private var pendingPauseOverride: (taskID: String, isPaused: Bool, until: Date)? = nil

    private init() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        store = JSONFileStore<[ScheduledLocation]>(
            url: AppGroupPaths.fileURL(named: "scheduled_locations.json"),
            encoder: encoder,
            decoder: decoder
        )
        if let savedStopTs = AppGroupPaths.sharedDefaults?.object(forKey: lastLocalStopDefaultsKey) as? Double {
            lastLocalStopAt = Date(timeIntervalSince1970: savedStopTs)
        }
        load()
        loadDaemonState(pruneOneOff: false)
        refreshDiagnostics()
    }

    private func setLastLocalStopAt(_ date: Date?) {
        lastLocalStopAt = date
        let defaults = AppGroupPaths.sharedDefaults
        if let date = date {
            defaults?.set(date.timeIntervalSince1970, forKey: lastLocalStopDefaultsKey)
        } else {
            defaults?.removeObject(forKey: lastLocalStopDefaultsKey)
        }
    }

    // MARK: Persistence

    private func load() {
        do {
            if let decoded = try store.load() {
                tasks = decoded
            }
        } catch {
            StorageLog.logger.error("Failed to load scheduled locations: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func save() {
        do {
            try store.save(tasks)
        } catch {
            StorageLog.logger.error("Failed to save scheduled locations: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Route coordinate storage

    static func routeFileURL(for taskID: UUID) -> URL {
        return URL(fileURLWithPath: routesDirectory)
            .appendingPathComponent("\(taskID.uuidString).json")
    }

    func saveRouteCoordinates(_ coords: [CLLocationCoordinate2D], for taskID: UUID) {
        let simplified: [CLLocationCoordinate2D]
        if coords.count > 2000 {
            simplified = SavedRouteManager.simplifyDouglasPeucker(coords, toleranceMeters: 1.5)
        } else {
            simplified = coords
        }
        let compact = simplified.map { [$0.latitude, $0.longitude] }
        let url = Self.routeFileURL(for: taskID)
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let data = try JSONSerialization.data(withJSONObject: compact, options: [])
            try data.write(to: url, options: .atomic)
        } catch {
            StorageLog.logger.error("Failed to save scheduled route coordinates: \(error.localizedDescription, privacy: .public)")
        }
    }

    func loadRouteCoordinates(for taskID: UUID) -> [CLLocationCoordinate2D] {
        let url = Self.routeFileURL(for: taskID)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        do {
            let data = try Data(contentsOf: url)
            guard let array = try JSONSerialization.jsonObject(with: data) as? [[Double]] else {
                StorageLog.logger.error("Unexpected scheduled route coordinate format for \(taskID.uuidString, privacy: .public)")
                return []
            }
            return array.compactMap { pair in
                guard pair.count >= 2 else { return nil }
                return CLLocationCoordinate2D(latitude: pair[0], longitude: pair[1])
            }
        } catch {
            StorageLog.logger.error("Failed to load scheduled route coordinates: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    func removeRouteCoordinates(for taskID: UUID) {
        let url = Self.routeFileURL(for: taskID)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            StorageLog.logger.error("Failed to remove scheduled route coordinates: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Mutations

    func upsert(
        _ task: ScheduledLocation,
        routeCoordinates: [CLLocationCoordinate2D]? = nil,
        disablingIDs: [UUID] = []
    ) {
        let now = Date()
        if !disablingIDs.isEmpty {
            let disableSet = Set(disablingIDs)
            for idx in tasks.indices where disableSet.contains(tasks[idx].id) {
                tasks[idx].isEnabled = false
                tasks[idx].updatedAt = now
            }
        }

        // Write route geometry before updating schedules.json so the daemon never
        // observes a simulateRoute task referencing a missing file.
        if task.action == .simulateRoute {
            if let coords = routeCoordinates, coords.count >= 2 {
                saveRouteCoordinates(coords, for: task.id)
            }
        } else {
            removeRouteCoordinates(for: task.id)
        }

        var stored = task
        stored.updatedAt = now
        if let index = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[index] = stored
        } else {
            tasks.insert(stored, at: 0)
        }
        save()
        syncDaemon()
    }

    func delete(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) where tasks.indices.contains(index) {
            removeRouteCoordinates(for: tasks[index].id)
            tasks.remove(at: index)
        }
        save()
        syncDaemon()
    }

    func delete(id: UUID) {
        removeRouteCoordinates(for: id)
        tasks.removeAll { $0.id == id }
        save()
        syncDaemon()
    }

    func setEnabled(id: UUID, enabled: Bool, disablingIDs: [UUID] = []) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        let now = Date()
        if !disablingIDs.isEmpty {
            let disableSet = Set(disablingIDs)
            for idx in tasks.indices where disableSet.contains(tasks[idx].id) {
                tasks[idx].isEnabled = false
                tasks[idx].updatedAt = now
            }
        }
        tasks[index].isEnabled = enabled
        tasks[index].updatedAt = now
        save()
        syncDaemon()
    }

    func batchImport(
        _ items: [(task: ScheduledLocation, routeCoordinates: [CLLocationCoordinate2D]?)],
        replaceExisting: Bool
    ) {
        let now = Date()
        if replaceExisting {
            for existing in tasks {
                removeRouteCoordinates(for: existing.id)
            }
            tasks.removeAll()
        }

        // Write route geometries before updating schedules.json so the daemon
        // never observes a simulateRoute task referencing a missing file.
        var preparedTasks: [ScheduledLocation] = []
        preparedTasks.reserveCapacity(items.count)
        for item in items {
            var stored = item.task
            stored.createdAt = now
            stored.updatedAt = now
            if stored.action == .simulateRoute,
               let coords = item.routeCoordinates,
               coords.count >= 2 {
                saveRouteCoordinates(coords, for: stored.id)
            }
            preparedTasks.append(stored)
        }

        if replaceExisting {
            tasks = preparedTasks
        } else {
            tasks.insert(contentsOf: preparedTasks, at: 0)
        }
        save()
        syncDaemon()
    }

    // MARK: Active daemon route control

    func stopActiveDaemonRoute(stopSimulation: Bool) {
        let now = Date()
        pendingStopTaskID = daemonStatus?.activeRoute?.taskID
        pendingStopAt = now
        pendingSpeedOverride = nil
        pendingPauseOverride = nil
        if stopSimulation {
            setLastLocalStopAt(now)
        }
        writeStopRouteSignal("stop")
        if stopSimulation {
            LocSimManager.stopLocSim()
        }
        clearActiveRouteOptimistically(stoppedSimulation: stopSimulation)
    }

    /// Stops any daemon-owned simulation (whether an active route or a static
    /// held location from a finished route / single-point schedule).
    func recordLocalStop(sendDaemonSignal: Bool) {
        let now = Date()
        setLastLocalStopAt(now)
        if let activeID = daemonStatus?.activeRoute?.taskID {
            pendingStopTaskID = activeID
            pendingStopAt = now
        }
        pendingSpeedOverride = nil
        pendingPauseOverride = nil
        if sendDaemonSignal {
            writeStopRouteSignal("stop")
        }
        clearActiveRouteOptimistically(stoppedSimulation: true)
    }

    func yieldActiveDaemonRoute() {
        let now = Date()
        pendingStopTaskID = daemonStatus?.activeRoute?.taskID
        pendingStopAt = now
        pendingSpeedOverride = nil
        pendingPauseOverride = nil
        writeStopRouteSignal("yield")
        clearActiveRouteOptimistically(stoppedSimulation: false)
    }

    func toggleActiveDaemonRoutePause() {
        guard let active = daemonStatus?.activeRoute else { return }
        setActiveDaemonRoutePaused(!active.isPaused)
    }

    func setActiveDaemonRoutePaused(_ paused: Bool) {
        guard var status = daemonStatus, let current = status.activeRoute else { return }
        let now = Date()
        writeRouteControl([
            "taskID": current.taskID,
            "paused": paused,
            "timestamp": Self.isoString(now)
        ])
        pendingPauseOverride = (
            taskID: current.taskID,
            isPaused: paused,
            until: now.addingTimeInterval(2.5)
        )
        status.activeRoute = ActiveDaemonRoute(
            taskID: current.taskID,
            taskName: current.taskName,
            startName: current.startName,
            endName: current.endName,
            travelMode: current.travelMode,
            startedAt: current.startedAt,
            estimatedEndAt: current.estimatedEndAt,
            progress: current.progress,
            speedMultiplier: current.speedMultiplier,
            speedMps: current.speedMps,
            traveledDistance: current.traveledDistance,
            totalDistance: current.totalDistance,
            stopOnArrival: current.stopOnArrival,
            isPaused: paused,
            currentLatitude: current.currentLatitude,
            currentLongitude: current.currentLongitude
        )
        daemonStatus = status
    }

    /// Updates speed for a currently running scheduled route seamlessly (no position jump)
    /// and persists the new speed back to the task configuration.
    func updateActiveDaemonRouteSpeed(taskID: UUID, speedMultiplier: Double) {
        let clamped = (min(max(speedMultiplier, 0.1), 10.0) * 10.0).rounded() / 10.0
        let existingTask = tasks.first(where: { $0.id == taskID })
        let travelMode = existingTask?.resolvedTravelMode
            ?? daemonStatus?.activeRoute?.resolvedTravelMode
            ?? .driving
        let effectiveSpeed = max(travelMode.speed * clamped, 0.1)
        let stopOnArrival = existingTask?.stopOnArrival ?? daemonStatus?.activeRoute?.stopOnArrival ?? false
        let taskName = existingTask?.name ?? daemonStatus?.activeRoute?.taskName ?? ""

        writeRouteControl([
            "taskID": taskID.uuidString,
            "speedMultiplier": clamped,
            "speedMps": effectiveSpeed,
            "stopOnArrival": stopOnArrival,
            "taskName": taskName,
            "timestamp": Self.isoString(Date())
        ])

        applyOptimisticRouteSettings(
            taskID: taskID.uuidString,
            taskName: taskName,
            speedMultiplier: clamped,
            speedMps: effectiveSpeed,
            stopOnArrival: stopOnArrival
        )

        if let index = tasks.firstIndex(where: { $0.id == taskID }) {
            tasks[index].routeSpeedMultiplier = clamped
            let dist = tasks[index].routeDistance ?? daemonStatus?.activeRoute?.totalDistance ?? 0
            if dist > 0 {
                tasks[index].routeDuration = max(dist / effectiveSpeed, 1.0)
            }
            tasks[index].updatedAt = Date()
            save()
            syncDaemon()
        }
    }

    /// Pushes live-editable fields (name, speed, stopOnArrival) to an active daemon route.
    func updateActiveDaemonRouteSettings(task: ScheduledLocation) {
        guard task.action == .simulateRoute else { return }
        let clamped = (task.resolvedSpeedMultiplier * 10.0).rounded() / 10.0
        let effectiveSpeed = max(task.resolvedTravelMode.speed * clamped, 0.1)

        writeRouteControl([
            "taskID": task.id.uuidString,
            "speedMultiplier": clamped,
            "speedMps": effectiveSpeed,
            "stopOnArrival": task.stopOnArrival,
            "taskName": task.name,
            "timestamp": Self.isoString(Date())
        ])

        applyOptimisticRouteSettings(
            taskID: task.id.uuidString,
            taskName: task.name,
            speedMultiplier: clamped,
            speedMps: effectiveSpeed,
            stopOnArrival: task.stopOnArrival
        )
    }

    func projectedEndDate(for active: ActiveDaemonRoute, atSpeedMultiplier multiplier: Double, now: Date = Date()) -> Date {
        let clamped = min(max(multiplier, 0.1), 10.0)
        let speedMps = max(active.resolvedTravelMode.speed * clamped, 0.1)
        let remainingDist: Double
        if let total = active.totalDistance, total > 0 {
            let traveled = active.traveledDistance ?? (total * active.progress)
            remainingDist = max(0, total - traveled)
        } else if let task = tasks.first(where: { $0.id.uuidString == active.taskID }),
                  let dist = task.routeDistance, dist > 0 {
            remainingDist = max(0, dist * (1.0 - active.progress))
        } else if let end = active.estimatedEndAt {
            let currentRemaining = max(0, end.timeIntervalSince(now))
            let ratio = max(active.speedMps, 0.1) / speedMps
            return now.addingTimeInterval(currentRemaining * ratio)
        } else {
            return now
        }
        return now.addingTimeInterval(remainingDist / speedMps)
    }

    /// Returns the earliest enabled upcoming task that would start before `projectedEnd`.
    func overlappingUpcomingTask(
        for active: ActiveDaemonRoute,
        projectedEnd: Date,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> (task: ScheduledLocation, fireDate: Date)? {
        var earliest: (task: ScheduledLocation, fireDate: Date)? = nil
        for other in tasks where other.isEnabled && other.id.uuidString != active.taskID {
            guard let next = other.nextFireDate(after: now, calendar: calendar) else { continue }
            if next <= projectedEnd {
                if earliest == nil || next < earliest!.fireDate {
                    earliest = (other, next)
                }
            }
        }
        return earliest
    }

    private func applyOptimisticRouteSettings(
        taskID: String,
        taskName: String,
        speedMultiplier: Double,
        speedMps: Double,
        stopOnArrival: Bool
    ) {
        guard var status = daemonStatus, let current = status.activeRoute, current.taskID == taskID else {
            return
        }
        let now = Date()
        let newEta = projectedEndDate(for: current, atSpeedMultiplier: speedMultiplier, now: now)
        pendingSpeedOverride = (
            taskID: taskID,
            speedMultiplier: speedMultiplier,
            speedMps: speedMps,
            estimatedEndAt: newEta,
            until: now.addingTimeInterval(2.5)
        )
        status.activeRoute = ActiveDaemonRoute(
            taskID: current.taskID,
            taskName: taskName.isEmpty ? current.taskName : taskName,
            startName: current.startName,
            endName: current.endName,
            travelMode: current.travelMode,
            startedAt: current.startedAt,
            estimatedEndAt: newEta,
            progress: current.progress,
            speedMultiplier: speedMultiplier,
            speedMps: speedMps,
            traveledDistance: current.traveledDistance,
            totalDistance: current.totalDistance,
            stopOnArrival: stopOnArrival,
            isPaused: current.isPaused,
            currentLatitude: current.currentLatitude,
            currentLongitude: current.currentLongitude
        )
        daemonStatus = status
    }

    private func writeRouteControl(_ payload: [String: Any]) {
        try? FileManager.default.createDirectory(
            atPath: Self.daemonDirectory,
            withIntermediateDirectories: true
        )
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: []) else { return }
        try? data.write(to: URL(fileURLWithPath: Self.routeControlPath), options: .atomic)
    }

    private func writeStopRouteSignal(_ command: String) {
        try? FileManager.default.createDirectory(
            atPath: Self.daemonDirectory,
            withIntermediateDirectories: true
        )
        let data = Data(command.utf8)
        try? data.write(to: URL(fileURLWithPath: Self.stopRouteSignalPath), options: .atomic)
    }

    private func clearActiveRouteOptimistically(stoppedSimulation: Bool) {
        if var status = daemonStatus {
            status.activeRoute = nil
            if stoppedSimulation {
                status.lastAction = "stopSimulation"
                status.lastRunAt = Date()
            }
            daemonStatus = status
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.loadDaemonState()
        }
    }

    // MARK: Sync with daemon

    /// Automatically disables one-off tasks that have already finished firing or expired,
    /// without disturbing any currently running task or daemon-held destination location.
    @discardableResult
    func pruneCompletedOneOffTasks(now: Date = Date(), syncIfChanged: Bool = true) -> Bool {
        let calendar = Calendar.current
        let lastFired = daemonStatus?.lastFiredByID ?? [:]
        let activeID = daemonStatus?.activeRoute?.taskID
        var changed = false

        for index in tasks.indices where tasks[index].repeatRule == .once && tasks[index].isEnabled {
            let task = tasks[index]
            let taskID = task.id.uuidString
            if taskID == activeID || taskID == pendingStopTaskID {
                continue
            }
            guard let rawDate = task.oneOffDate else { continue }
            let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: rawDate)
            let scheduledStart = calendar.date(from: comps) ?? rawDate

            let alreadyFired = (lastFired[taskID].map { $0 >= scheduledStart } ?? false)
            let routeWindowPassed = task.action == .simulateRoute
                && now.timeIntervalSince(scheduledStart) >= task.effectiveDurationSeconds
            let catchUpExpired = now.timeIntervalSince(scheduledStart) > ScheduledLocation.catchUpWindow

            if alreadyFired || routeWindowPassed || catchUpExpired {
                tasks[index].isEnabled = false
                tasks[index].updatedAt = now
                changed = true
            }
        }

        if changed {
            save()
            if syncIfChanged {
                syncDaemon()
            }
        }
        return changed
    }

    /// Called when the app launches / returns to the foreground: prunes
    /// expired/completed one-off tasks, reinstalls the daemon definition and refreshes
    /// the status read from the daemon state file.
    func resyncOnLaunch(completion: (() -> Void)? = nil) {
        loadDaemonState(pruneOneOff: false)
        pruneCompletedOneOffTasks(syncIfChanged: false)
        refreshDaemonHeartbeat()
        syncDaemon(completion: completion)
    }

    // MARK: Daemon heartbeat

    /// The resident scheduler daemon writes this file every few seconds, so
    /// it is the most reliable indicator that the daemon is actually alive
    /// (and lets manually installed RootHide daemons be detected).
    func refreshDaemonHeartbeat() {
        daemonHeartbeatFresh = Self.heartbeatIsFresh()
        daemonHeartbeatInfo = Self.readHeartbeatInfo()
    }

    private static func readHeartbeatInfo() -> DaemonHeartbeatInfo? {
        guard let data = FileManager.default.contents(atPath: daemonHeartbeatPath),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let pid = (dict["pid"] as? NSNumber)?.intValue
        let version = (dict["protocolVersion"] as? NSNumber)?.intValue ?? 1
        let time = (dict["time"] as? String).flatMap(Self.parseISO)
            ?? ((try? FileManager.default.attributesOfItem(atPath: daemonHeartbeatPath))?[.modificationDate] as? Date)
        return DaemonHeartbeatInfo(pid: pid, protocolVersion: version, timestamp: time)
    }

    private static func heartbeatIsFresh() -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: daemonHeartbeatPath),
              let modified = attributes[.modificationDate] as? Date else {
            return false
        }
        return Date().timeIntervalSince(modified) < 30
    }

    private static func heartbeatProtocolVersion() -> Int {
        guard let data = FileManager.default.contents(atPath: daemonHeartbeatPath),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let version = dict["protocolVersion"] as? Int else {
            return 1
        }
        return version
    }

    /// Stable fingerprint of everything that affects the installed daemon.
    private func currentFingerprint(_ snapshot: [ScheduledLocation]? = nil) -> String {
        let calendar = Calendar.current
        let payloads = (snapshot ?? tasks).map { DaemonSchedulePayload(task: $0, calendar: calendar) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(payloads)) ?? Data()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        // Reinstall when the bundled helper binary itself changes (e.g. a
        // development rebuild with the same marketing version).
        let helperPath = RootHelper.whatsthePath()
        let attributes = try? FileManager.default.attributesOfItem(atPath: helperPath)
        let helperSize = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let helperDate = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return "\(version)|\(Self.requiredDaemonProtocolVersion)|\(helperSize)|\(Int(helperDate))|\(data.base64EncodedString())"
    }

    func syncDaemon(completion: (() -> Void)? = nil) {
        let snapshot = tasks
        DispatchQueue.main.async {
            self.isSyncing = true
        }

        syncQueue.async { [weak self] in
            guard let self = self else { return }
            let calendar = Calendar.current
            let tempDir = FileManager.default.temporaryDirectory
            let helperPath = RootHelper.whatsthePath()

            // 1. Hand the schedules to the daemon through the shared App
            //    Group container (writable by the app, readable by launchd).
            let schedules = snapshot.map { DaemonSchedulePayload(task: $0, calendar: calendar) }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            var message = ""
            var installed = false
            var cleanupSucceeded = false

            if let data = try? encoder.encode(schedules) {
                let url = URL(fileURLWithPath: Self.schedulesPath)
                try? FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                do {
                    try data.write(to: url, options: .atomic)
                } catch {
                    message = String(
                        format: String(localized: "Failed to write schedules: %@"),
                        error.localizedDescription
                    )
                }
            } else {
                message = String(localized: "Failed to encode schedules")
            }

            // 2. Install or remove the launchd daemon depending on whether
            //    at least one enabled, schedulable task exists.
            let schedulable = snapshot.filter { task in
                guard task.isEnabled else { return false }
                if task.action == .simulateRoute {
                    let routePath = Self.routesDirectory + "/\(task.id.uuidString).json"
                    guard FileManager.default.fileExists(atPath: routePath) else { return false }
                }
                switch task.repeatRule {
                case .weekly: return !task.weekdays.isEmpty
                case .once: return task.oneOffDate != nil
                case .daily: return true
                }
            }

            let heartbeatFresh = Self.heartbeatIsFresh()
            let protocolUpToDate = Self.heartbeatProtocolVersion() >= Self.requiredDaemonProtocolVersion
            if heartbeatFresh && protocolUpToDate {
                // The resident daemon is already running at a compatible protocol
                // version; schedules were just rewritten and picked up on next poll.
                installed = true
                if message.isEmpty {
                    message = String(localized: "Daemon running")
                }
            } else if schedulable.isEmpty {
                let code = RootHelper.uninstallScheduleDaemon(label: Self.daemonLabel)
                installed = false
                cleanupSucceeded = (code == 0)
                if code == 0 {
                    if message.isEmpty {
                        message = String(localized: "No enabled tasks; daemon removed")
                    }
                } else {
                    message = String(
                        format: String(localized: "Failed to remove daemon (code %d)"),
                        code
                    )
                }
            } else {
                let plist = Self.daemonPlist()
                let plistURL = tempDir.appendingPathComponent("andromeda_scheduler.plist")
                do {
                    try plist.write(to: plistURL, atomically: true, encoding: .utf8)
                    let code = RootHelper.installScheduleDaemon(
                        helperPath: helperPath,
                        plistPath: plistURL.path,
                        label: Self.daemonLabel
                    )
                    installed = (code == 0)
                    message = installed
                        ? String(localized: "Daemon installed")
                        : String(
                            format: String(localized: "Daemon install failed (code %d)"),
                            code
                        )
                } catch {
                    message = String(localized: "Failed to write daemon plist")
                }
            }

            let fingerprint = self.currentFingerprint(snapshot)

            DispatchQueue.main.async {
                self.daemonInstalled = installed
                self.lastSyncMessage = message
                self.isSyncing = false
                self.loadDaemonState(pruneOneOff: false)
                self.refreshDaemonHeartbeat()
                self.refreshDiagnostics()
                if !installed && !schedulable.isEmpty {
                    // Surface the last helper log line right in the status row.
                    if let lastLine = self.diagnosticTail
                        .split(separator: "\n", omittingEmptySubsequences: true)
                        .last
                        .map(String.init) {
                        let trimmed = lastLine.count > 180 ? String(lastLine.suffix(180)) : lastLine
                        self.lastSyncMessage = "\(message) · \(trimmed)"
                    }
                }
                if installed || cleanupSucceeded {
                    let defaults = AppGroupPaths.sharedDefaults
                    defaults?.set(fingerprint, forKey: self.fingerprintDefaultsKey)
                    defaults?.set(installed, forKey: self.installedDefaultsKey)
                }
                completion?()
            }
        }
    }

    /// Resident polling daemon. It reads `schedules.json` from the shared
    /// App Group container every few seconds, so task edits never require
    /// regenerating or reloading this plist.
    static func daemonPlist() -> String {
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(Self.daemonLabel)</string>
            <key>ProgramArguments</key>
            <array>
                <string>__ANDROMEDA_HELPER_PATH__</string>
                <string>schedulerloop</string>
                <string>\(Self.daemonLabel)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
            <key>KeepAlive</key>
            <true/>
            <key>ThrottleInterval</key>
            <integer>5</integer>
            <key>ProcessType</key>
            <string>Background</string>
            <key>StandardOutPath</key>
            <string>\(Self.daemonDirectory)/daemon-stdout.log</string>
            <key>StandardErrorPath</key>
            <string>\(Self.daemonDirectory)/daemon-stderr.log</string>
        </dict>
        </plist>
        """
    }

    // MARK: Daemon state

    func loadDaemonState(pruneOneOff: Bool = true) {
        refreshDaemonHeartbeat()
        guard let data = FileManager.default.contents(atPath: Self.statePath),
              let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else {
            return
        }

        let now = Date()
        var fired: [String: Date] = [:]
        if let raw = dictionary["lastFiredByID"] as? [String: String] {
            for (key, value) in raw {
                if let date = Self.parseISO(value) {
                    fired[key] = date
                }
            }
        }

        var activeRoute: ActiveDaemonRoute? = nil
        if let rawRoute = dictionary["activeRoute"] as? [String: Any],
           let taskID = rawRoute["taskID"] as? String {
            let taskName = rawRoute["taskName"] as? String ?? ""
            let startName = rawRoute["startName"] as? String ?? ""
            let endName = rawRoute["endName"] as? String ?? ""
            let travelMode = rawRoute["travelMode"] as? String
            let startedAt = (rawRoute["startedAt"] as? String).flatMap(Self.parseISO)
            var estimatedEndAt = (rawRoute["estimatedEndAt"] as? String).flatMap(Self.parseISO)
            let progress = (rawRoute["progress"] as? NSNumber)?.doubleValue ?? 0
            let matchedTask = tasks.first(where: { $0.id.uuidString == taskID })
            let resolvedMode = travelMode.flatMap(TravelMode.init(rawValue:)) ?? matchedTask?.resolvedTravelMode ?? .driving
            var speedMps = (rawRoute["speedMps"] as? NSNumber)?.doubleValue ?? matchedTask?.effectiveSpeedMps ?? resolvedMode.speed
            var speedMultiplier = (rawRoute["speedMultiplier"] as? NSNumber)?.doubleValue
                ?? matchedTask?.resolvedSpeedMultiplier
                ?? min(max(speedMps / max(resolvedMode.speed, 0.1), 0.1), 10.0)
            let traveledDistance = (rawRoute["traveledDistance"] as? NSNumber)?.doubleValue
            let totalDistance = (rawRoute["totalDistance"] as? NSNumber)?.doubleValue ?? matchedTask?.routeDistance
            let stopOnArrival = (rawRoute["stopOnArrival"] as? NSNumber)?.boolValue ?? matchedTask?.stopOnArrival ?? false
            var isPaused = (rawRoute["isPaused"] as? NSNumber)?.boolValue ?? false
            let lat = (rawRoute["latitude"] as? NSNumber)?.doubleValue
            let lon = (rawRoute["longitude"] as? NSNumber)?.doubleValue

            // Suppress stale activeRoute briefly right after user taps Stop until daemon writes updated state.
            let suppressedByStop: Bool = {
                guard let stopID = pendingStopTaskID, let stopTime = pendingStopAt, stopID == taskID else {
                    return false
                }
                return now.timeIntervalSince(stopTime) < 3.5
            }()

            if !suppressedByStop {
                // Keep optimistic speed smoothly while daemon processes route-control.json (<= 1s).
                if let override = pendingSpeedOverride, override.taskID == taskID {
                    if abs(speedMultiplier - override.speedMultiplier) < 0.05 || now >= override.until {
                        pendingSpeedOverride = nil
                    } else {
                        speedMultiplier = override.speedMultiplier
                        speedMps = override.speedMps
                        estimatedEndAt = override.estimatedEndAt ?? estimatedEndAt
                    }
                }

                if let pauseOverride = pendingPauseOverride, pauseOverride.taskID == taskID {
                    if isPaused == pauseOverride.isPaused || now >= pauseOverride.until {
                        pendingPauseOverride = nil
                    } else {
                        isPaused = pauseOverride.isPaused
                    }
                }

                activeRoute = ActiveDaemonRoute(
                    taskID: taskID,
                    taskName: taskName,
                    startName: startName,
                    endName: endName,
                    travelMode: travelMode ?? matchedTask?.routeTravelMode,
                    startedAt: startedAt,
                    estimatedEndAt: estimatedEndAt,
                    progress: min(max(progress, 0), 1),
                    speedMultiplier: min(max(speedMultiplier, 0.1), 10.0),
                    speedMps: max(speedMps, 0.1),
                    traveledDistance: traveledDistance,
                    totalDistance: totalDistance,
                    stopOnArrival: stopOnArrival,
                    isPaused: isPaused,
                    currentLatitude: lat,
                    currentLongitude: lon
                )
            }
        } else {
            pendingStopTaskID = nil
            pendingStopAt = nil
            pendingSpeedOverride = nil
            pendingPauseOverride = nil
        }

        let lastRunAt = (dictionary["lastRunAt"] as? String).flatMap(Self.parseISO)
        let lastAction = dictionary["lastAction"] as? String
        if lastAction == "stopSimulation", let runAt = lastRunAt,
           let localStop = lastLocalStopAt, runAt >= localStop {
            setLastLocalStopAt(nil)
        }

        let status = DaemonStatus(
            lastRunAt: lastRunAt,
            lastAction: lastAction,
            lastTaskName: dictionary["lastTaskName"] as? String,
            lastResult: dictionary["lastResult"] as? String,
            lastLatitude: (dictionary["lastLatitude"] as? NSNumber)?.doubleValue,
            lastLongitude: (dictionary["lastLongitude"] as? NSNumber)?.doubleValue,
            lastFiredByID: fired,
            activeRoute: activeRoute
        )
        daemonStatus = status

        // Auto-disable completed one-off tasks once daemon finishes them (does not stop held destination location).
        if pruneOneOff && (activeRoute == nil || pendingStopTaskID == nil) {
            pruneCompletedOneOffTasks(now: now, syncIfChanged: true)
        }
    }

    // MARK: Diagnostics

    /// Refreshes the in-app log tail and copies daemon-side diagnostics into
    /// the app's Documents folder, where they can be pulled over USB (AFC)
    /// without an SSH server on the device.
    func refreshDiagnostics() {
        exportDiagnosticsFiles()
        diagnosticTail = Self.readLogTail(maxLines: 60)
    }

    private func exportDiagnosticsFiles() {
        let manager = FileManager.default
        guard let documents = manager.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let directory = documents.appendingPathComponent("AndromedaDiagnostics", isDirectory: true)
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)

        let sources = [
            Self.daemonLogPath,
            Self.statePath,
            Self.schedulesPath,
            "/var/jb/Library/LaunchDaemons/\(Self.daemonLabel).plist",
            "/Library/LaunchDaemons/\(Self.daemonLabel).plist"
        ]

        for source in sources where manager.fileExists(atPath: source) {
            let destination = directory.appendingPathComponent((source as NSString).lastPathComponent)
            try? manager.removeItem(at: destination)
            try? manager.copyItem(atPath: source, toPath: destination.path)
        }
    }

    private static func readLogTail(maxLines: Int) -> String {
        guard let data = FileManager.default.contents(atPath: daemonLogPath) else {
            return String(localized: "No daemon log yet.")
        }
        let text = String(decoding: data, as: UTF8.self)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        return lines.suffix(maxLines).joined(separator: "\n")
    }

    // MARK: Catch-up

    /// A task whose most recent occurrence was missed (device rebooted,
    /// jailbreak inactive, daemon not installed) within the catch-up window.
    func pendingCatchUp(now: Date = Date()) -> CatchUp? {
        loadDaemonState()
        let calendar = Calendar.current
        let caughtUp = loadCaughtUpMap()
        var best: CatchUp? = nil

        for task in tasks where task.isEnabled {
            guard let candidate = task.mostRecentCandidate(now: now, calendar: calendar) else { continue }
            guard now.timeIntervalSince(candidate) <= ScheduledLocation.catchUpWindow else { continue }
            // Never catch up a scheduled route whose planned end time has already passed.
            if task.action == .simulateRoute && now.timeIntervalSince(candidate) >= task.effectiveDurationSeconds {
                continue
            }
            // Never "catch up" an occurrence that predates the task itself
            // (creation or the last edit/toggle).
            guard candidate >= max(task.createdAt, task.updatedAt) else { continue }
            let lastDaemon = daemonStatus?.lastFiredByID[task.id.uuidString] ?? .distantPast
            let lastLocal = caughtUp[task.id.uuidString].flatMap(Self.parseISO) ?? .distantPast
            if max(lastDaemon, lastLocal) >= candidate { continue }
            if let current = best, current.candidate >= candidate { continue }
            best = CatchUp(task: task, candidate: candidate)
        }
        return best
    }

    /// Records a catch-up so it isn't applied again on the next app launch,
    /// and asks the daemon to remember the same timestamp when possible.
    func markCaughtUp(task: ScheduledLocation, at candidate: Date) {
        var caughtUp = loadCaughtUpMap()
        caughtUp[task.id.uuidString] = Self.isoString(candidate)
        AppGroupPaths.sharedDefaults?.set(caughtUp, forKey: catchUpDefaultsKey)

        let timestamp = Self.isoString(candidate)
        DispatchQueue.global(qos: .utility).async {
            _ = RootHelper.seedScheduledTask(id: task.id.uuidString, timestamp: timestamp)
        }
    }

    private func loadCaughtUpMap() -> [String: String] {
        return AppGroupPaths.sharedDefaults?
            .dictionary(forKey: catchUpDefaultsKey) as? [String: String] ?? [:]
    }

    // MARK: Route-simulation heartbeat

    /// While the app is in the foreground replaying a route, its 1 Hz timer
    /// owns the simulated position. The daemon reads this heartbeat and
    /// yields instead of fighting it.
    func setRouteSimulationActive(_ active: Bool) {
        if active {
            startHeartbeat()
        } else {
            stopHeartbeat()
        }
    }

    private func startHeartbeat() {
        guard heartbeatTimer == nil else {
            writeHeartbeat()
            return
        }
        try? FileManager.default.createDirectory(
            atPath: Self.daemonDirectory,
            withIntermediateDirectories: true
        )
        writeHeartbeat()
        let timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.writeHeartbeat()
        }
        RunLoop.main.add(timer, forMode: .common)
        heartbeatTimer = timer
    }

    private func stopHeartbeat() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        try? FileManager.default.removeItem(atPath: Self.heartbeatPath)
    }

    private func writeHeartbeat() {
        try? FileManager.default.createDirectory(
            atPath: Self.daemonDirectory,
            withIntermediateDirectories: true
        )
        let data = Data("route-simulation-active".utf8)
        try? data.write(to: URL(fileURLWithPath: Self.heartbeatPath))
    }

    // MARK: ISO helpers

    static func isoString(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }

    static func parseISO(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: string) {
            return date
        }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: string)
    }
}
