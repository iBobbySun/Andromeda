//
//  ScheduleEngine.swift
//  AndromedaCore
//
//  Pure scheduling math shared by the app and covered by the shared
//  TestVectors/schedule_candidates.json vectors (mirrored by the Objective-C
//  daemon implementation RHMostRecentCandidate in RootHelper/RHSchedulerMath.m).
//

import Foundation

/// Minimal read-only view of a scheduled task needed by `ScheduleEngine`.
public protocol ScheduleTask {
    var id: UUID { get }
    var repeatRule: ScheduleRepeatRule { get }
    var hour: Int { get }
    var minute: Int { get }
    var weekdays: [Int] { get }
    var oneOffDate: Date? { get }
    var isEnabled: Bool { get }
    var effectiveDurationSeconds: TimeInterval { get }
}

public enum ScheduleEngine {

    // MARK: - Candidate dates

    /// Most recent occurrence that is already due at `now`.
    public static func mostRecentCandidate<T: ScheduleTask>(
        for task: T,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> Date? {
        let effectiveNow = now

        switch task.repeatRule {
        case .once:
            guard let date = task.oneOffDate, date <= effectiveNow else { return nil }
            return date
        case .daily:
            for offset in 0...1 {
                guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
                var components = calendar.dateComponents([.year, .month, .day], from: day)
                components.hour = task.hour
                components.minute = task.minute
                components.second = 0
                if let candidate = calendar.date(from: components), candidate <= effectiveNow {
                    return candidate
                }
            }
            return nil
        case .weekly:
            guard !task.weekdays.isEmpty else { return nil }
            for offset in 0...7 {
                guard let day = calendar.date(byAdding: .day, value: -offset, to: now) else { continue }
                var components = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
                guard let weekday = components.weekday, task.weekdays.contains(weekday) else { continue }
                components.hour = task.hour
                components.minute = task.minute
                components.second = 0
                if let candidate = calendar.date(from: components), candidate <= effectiveNow {
                    return candidate
                }
            }
            return nil
        }
    }

    /// Next occurrence strictly in the future, used for display and overlap projections.
    public static func nextFireDate<T: ScheduleTask>(
        for task: T,
        after now: Date = Date(),
        calendar: Calendar = .current
    ) -> Date? {
        switch task.repeatRule {
        case .once:
            guard let date = task.oneOffDate, date > now else { return nil }
            return date
        case .daily:
            for offset in 0...1 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
                var components = calendar.dateComponents([.year, .month, .day], from: day)
                components.hour = task.hour
                components.minute = task.minute
                components.second = 0
                if let candidate = calendar.date(from: components), candidate > now {
                    return candidate
                }
            }
            return nil
        case .weekly:
            guard !task.weekdays.isEmpty else { return nil }
            for offset in 0...7 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
                var components = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
                guard let weekday = components.weekday, task.weekdays.contains(weekday) else { continue }
                components.hour = task.hour
                components.minute = task.minute
                components.second = 0
                if let candidate = calendar.date(from: components), candidate > now {
                    return candidate
                }
            }
            return nil
        }
    }

    // MARK: - Conflicts

    /// Returns the enabled tasks from `existing` whose active interval overlaps `candidate`.
    public static func conflictingTasks<T: ScheduleTask>(
        for candidate: T,
        against existing: [T],
        calendar: Calendar = .current
    ) -> [T] {
        guard isEligibleForConflict(candidate) else { return [] }
        let probe = TaskSnapshot(candidate)
        var results: [T] = []
        for other in existing where other.id != candidate.id && other.isEnabled {
            guard isEligibleForConflict(other) else { continue }
            if tasksOverlap(probe, TaskSnapshot(other), calendar: calendar) {
                results.append(other)
            }
        }
        return results
    }

    public static func hasConflict<T: ScheduleTask>(
        task: T,
        in allTasks: [T],
        calendar: Calendar = .current
    ) -> Bool {
        return !conflictingTasks(for: task, against: allTasks, calendar: calendar).isEmpty
    }

    /// Finds the next conflict-free start time strictly after the conflicting task's end.
    public static func suggestedNextStart<T: ScheduleTask>(
        for candidate: T,
        against existing: [T],
        calendar: Calendar = .current
    ) -> (hour: Int, minute: Int, oneOffDate: Date?)? {
        guard candidate.isEnabled else {
            return (candidate.hour, candidate.minute, candidate.oneOffDate)
        }

        let existingSnapshots = existing.map { TaskSnapshot($0) }

        if candidate.repeatRule == .once {
            guard let initialDate = candidate.oneOffDate else { return nil }
            let initialMinute = floorToMinute(initialDate, calendar: calendar)
            let limit = initialMinute.addingTimeInterval(weekSeconds)
            var probe = TaskSnapshot(candidate)
            var currentDate = initialMinute

            var steps = 0
            while currentDate <= limit && steps < 10_080 {
                probe.oneOffDate = currentDate
                let comps = calendar.dateComponents([.hour, .minute], from: currentDate)
                probe.hour = comps.hour ?? probe.hour
                probe.minute = comps.minute ?? probe.minute

                let found = conflictingSnapshots(for: probe, against: existingSnapshots, calendar: calendar)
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
        var probe = TaskSnapshot(candidate)

        while !visited.contains(minuteOfDay) && visited.count < 1440 {
            visited.insert(minuteOfDay)
            probe.hour = minuteOfDay / 60
            probe.minute = minuteOfDay % 60

            let found = conflictingSnapshots(for: probe, against: existingSnapshots, calendar: calendar)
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

    private static let daySeconds: Double = 86_400
    private static let weekSeconds: Double = 7 * 86_400

    private struct TaskSnapshot {
        let id: UUID
        let repeatRule: ScheduleRepeatRule
        var hour: Int
        var minute: Int
        let weekdays: [Int]
        var oneOffDate: Date?
        let isEnabled: Bool
        let effectiveDurationSeconds: TimeInterval

        init<T: ScheduleTask>(_ task: T) {
            id = task.id
            repeatRule = task.repeatRule
            hour = task.hour
            minute = task.minute
            weekdays = task.weekdays
            oneOffDate = task.oneOffDate
            isEnabled = task.isEnabled
            effectiveDurationSeconds = task.effectiveDurationSeconds
        }
    }

    private static func isEligibleForConflict<T: ScheduleTask>(_ task: T) -> Bool {
        guard task.isEnabled else { return false }
        if task.repeatRule == .weekly && task.weekdays.isEmpty { return false }
        if task.repeatRule == .once && task.oneOffDate == nil { return false }
        return true
    }

    private static func conflictingSnapshots(
        for candidate: TaskSnapshot,
        against existing: [TaskSnapshot],
        calendar: Calendar
    ) -> [TaskSnapshot] {
        guard candidate.isEnabled else { return [] }
        if candidate.repeatRule == .weekly && candidate.weekdays.isEmpty { return [] }
        if candidate.repeatRule == .once && candidate.oneOffDate == nil { return [] }

        var results: [TaskSnapshot] = []
        for other in existing where other.id != candidate.id && other.isEnabled {
            if other.repeatRule == .weekly && other.weekdays.isEmpty { continue }
            if other.repeatRule == .once && other.oneOffDate == nil { continue }
            if tasksOverlap(candidate, other, calendar: calendar) {
                results.append(other)
            }
        }
        return results
    }

    private static func tasksOverlap(
        _ a: TaskSnapshot,
        _ b: TaskSnapshot,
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

    private static func weeklyActiveDays(for task: TaskSnapshot) -> [Int] {
        switch task.repeatRule {
        case .daily: return Array(1...7)
        case .weekly: return Array(Set(task.weekdays.filter { (1...7).contains($0) })).sorted()
        case .once: return []
        }
    }

    private static func recurringIntervalsInWeek(for task: TaskSnapshot) -> [(start: TimeInterval, end: TimeInterval)] {
        let days = weeklyActiveDays(for: task)
        let duration = task.effectiveDurationSeconds
        let baseSeconds = Double(task.hour * 3600 + task.minute * 60)
        return days.map { weekday in
            let start = Double(weekday - 1) * daySeconds + baseSeconds
            return (start, start + duration)
        }
    }

    private static func recurringOverlapsRecurring(
        _ a: TaskSnapshot,
        _ b: TaskSnapshot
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
        oneOff: TaskSnapshot,
        recurring: TaskSnapshot,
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
        for probe: TaskSnapshot,
        conflicts: [TaskSnapshot],
        calendar: Calendar
    ) -> Date? {
        guard let rawDate = probe.oneOffDate else { return nil }
        let startOnce = normalizedOneOffStart(rawDate, calendar: calendar)
        let endOnce = startOnce.addingTimeInterval(probe.effectiveDurationSeconds)
        var maxEnd: Date? = nil

        for other in conflicts {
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
        for probe: TaskSnapshot,
        conflicts: [TaskSnapshot],
        calendar: Calendar
    ) -> Int? {
        let probeIntervals = recurringIntervalsInWeek(for: probe)
        var maxJumpSeconds: TimeInterval = 0

        for other in conflicts {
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
