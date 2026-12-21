import XCTest
@testable import AndromedaCore

final class ScheduleEngineTests: XCTestCase {

    private struct TestTask: ScheduleTask, Equatable {
        var id: UUID = UUID()
        var repeatRule: ScheduleRepeatRule
        var hour: Int
        var minute: Int
        var weekdays: [Int] = []
        var oneOffDate: Date? = nil
        var isEnabled: Bool = true
        var effectiveDurationSeconds: TimeInterval = 0
    }

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = 0
        components.timeZone = calendar.timeZone
        return calendar.date(from: components)!
    }

    // MARK: - Shared vectors

    private struct VectorFile: Decodable {
        let timezone: String
        let cases: [VectorCase]
    }

    private struct VectorCase: Decodable {
        let name: String
        let `repeat`: String
        let hour: Int
        let minute: Int
        let weekdays: [Int]
        let year: Int?
        let month: Int?
        let day: Int?
        let now: String
        let expected: String?
    }

    private func testVectorsURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // AndromedaCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // AndromedaCore
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("TestVectors/schedule_candidates.json")
    }

    func testMostRecentCandidateMatchesSharedVectors() throws {
        let data = try Data(contentsOf: testVectorsURL())
        let file = try JSONDecoder().decode(VectorFile.self, from: data)
        XCTAssertFalse(file.cases.isEmpty)

        var vectorCalendar = Calendar(identifier: .gregorian)
        vectorCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: file.timezone))

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        for vector in file.cases {
            let rule = try XCTUnwrap(ScheduleRepeatRule(rawValue: vector.repeat), vector.name)
            var oneOffDate: Date?
            if rule == .once {
                var components = DateComponents()
                components.year = vector.year
                components.month = vector.month
                components.day = vector.day
                components.hour = vector.hour
                components.minute = vector.minute
                components.second = 0
                components.timeZone = vectorCalendar.timeZone
                oneOffDate = vectorCalendar.date(from: components)
            }

            let task = TestTask(
                repeatRule: rule,
                hour: vector.hour,
                minute: vector.minute,
                weekdays: vector.weekdays,
                oneOffDate: oneOffDate,
                isEnabled: true,
                effectiveDurationSeconds: 0
            )
            let now = try XCTUnwrap(iso.date(from: vector.now), vector.name)
            let actual = ScheduleEngine.mostRecentCandidate(for: task, now: now, calendar: vectorCalendar)

            if let expectedString = vector.expected {
                let expected = try XCTUnwrap(iso.date(from: expectedString), vector.name)
                XCTAssertNotNil(actual, vector.name)
                XCTAssertEqual(actual?.timeIntervalSince1970 ?? 0, expected.timeIntervalSince1970, accuracy: 0.001, vector.name)
            } else {
                XCTAssertNil(actual, vector.name)
            }
        }
    }

    // MARK: - nextFireDate

    func testNextFireDateDaily() {
        let task = TestTask(repeatRule: .daily, hour: 8, minute: 0)
        XCTAssertEqual(
            ScheduleEngine.nextFireDate(for: task, after: date(2026, 3, 10, 7, 30), calendar: calendar),
            date(2026, 3, 10, 8, 0)
        )
        XCTAssertEqual(
            ScheduleEngine.nextFireDate(for: task, after: date(2026, 3, 10, 8, 0), calendar: calendar),
            date(2026, 3, 11, 8, 0)
        )
    }

    func testNextFireDateWeekly() {
        // 2026-03-10 is a Tuesday (weekday 3); weekday 5 is Thursday 2026-03-12.
        let task = TestTask(repeatRule: .weekly, hour: 9, minute: 0, weekdays: [3, 5])
        XCTAssertEqual(
            ScheduleEngine.nextFireDate(for: task, after: date(2026, 3, 10, 8, 0), calendar: calendar),
            date(2026, 3, 10, 9, 0)
        )
        XCTAssertEqual(
            ScheduleEngine.nextFireDate(for: task, after: date(2026, 3, 10, 9, 0), calendar: calendar),
            date(2026, 3, 12, 9, 0)
        )
        let empty = TestTask(repeatRule: .weekly, hour: 9, minute: 0, weekdays: [])
        XCTAssertNil(ScheduleEngine.nextFireDate(for: empty, after: date(2026, 3, 10, 8, 0), calendar: calendar))
    }

    func testNextFireDateOnce() {
        let future = date(2026, 3, 11, 8, 30)
        let task = TestTask(repeatRule: .once, hour: 8, minute: 30, oneOffDate: future)
        XCTAssertEqual(
            ScheduleEngine.nextFireDate(for: task, after: date(2026, 3, 10, 9, 0), calendar: calendar),
            future
        )
        XCTAssertNil(ScheduleEngine.nextFireDate(for: task, after: future, calendar: calendar))
        XCTAssertNil(ScheduleEngine.nextFireDate(for: TestTask(repeatRule: .once, hour: 8, minute: 30), after: date(2026, 3, 10, 9, 0), calendar: calendar))
    }

    // MARK: - Conflict detection

    func testSameTimeDailyTasksConflict() {
        let a = TestTask(repeatRule: .daily, hour: 8, minute: 0)
        let b = TestTask(repeatRule: .daily, hour: 8, minute: 0)
        XCTAssertEqual(ScheduleEngine.conflictingTasks(for: a, against: [a, b], calendar: calendar).map(\.id), [b.id])
        XCTAssertTrue(ScheduleEngine.hasConflict(task: a, in: [a, b], calendar: calendar))
    }

    func testPointTasksOneMinuteApartDoNotConflict() {
        let a = TestTask(repeatRule: .daily, hour: 8, minute: 0)
        let b = TestTask(repeatRule: .daily, hour: 8, minute: 1)
        XCTAssertTrue(ScheduleEngine.conflictingTasks(for: a, against: [b], calendar: calendar).isEmpty)
        XCTAssertFalse(ScheduleEngine.hasConflict(task: a, in: [b], calendar: calendar))
    }

    func testRouteDurationConflictBoundaries() {
        let route = TestTask(repeatRule: .daily, hour: 8, minute: 0, effectiveDurationSeconds: 3600)
        let during = TestTask(repeatRule: .daily, hour: 8, minute: 30)
        let atEnd = TestTask(repeatRule: .daily, hour: 9, minute: 0)
        let afterEnd = TestTask(repeatRule: .daily, hour: 9, minute: 1)

        XCTAssertEqual(ScheduleEngine.conflictingTasks(for: during, against: [route], calendar: calendar).map(\.id), [route.id])
        XCTAssertEqual(ScheduleEngine.conflictingTasks(for: atEnd, against: [route], calendar: calendar).map(\.id), [route.id])
        XCTAssertTrue(ScheduleEngine.conflictingTasks(for: afterEnd, against: [route], calendar: calendar).isEmpty)
    }

    func testWeeklyTasksDifferentDaysDoNotConflict() {
        // Wednesday (4) vs Friday (6)
        let wednesday = TestTask(repeatRule: .weekly, hour: 8, minute: 0, weekdays: [4], effectiveDurationSeconds: 3600)
        let friday = TestTask(repeatRule: .weekly, hour: 8, minute: 30, weekdays: [6])
        XCTAssertTrue(ScheduleEngine.conflictingTasks(for: friday, against: [wednesday], calendar: calendar).isEmpty)

        let wednesdayPoint = TestTask(repeatRule: .weekly, hour: 8, minute: 30, weekdays: [4])
        XCTAssertEqual(
            ScheduleEngine.conflictingTasks(for: wednesdayPoint, against: [wednesday], calendar: calendar).map(\.id),
            [wednesday.id]
        )
    }

    func testCrossMidnightDailyRouteConflictsWithNextDayEarlyTask() {
        // 23:30 + 1h crosses into the next day at 00:30.
        let lateRoute = TestTask(repeatRule: .daily, hour: 23, minute: 30, effectiveDurationSeconds: 3600)
        let early = TestTask(repeatRule: .daily, hour: 0, minute: 15)
        XCTAssertEqual(ScheduleEngine.conflictingTasks(for: early, against: [lateRoute], calendar: calendar).map(\.id), [lateRoute.id])
    }

    func testOnceTaskOverlapsRecurringTask() {
        // 2026-03-10 is Tuesday (weekday 3).
        let recurring = TestTask(repeatRule: .weekly, hour: 8, minute: 0, weekdays: [3], effectiveDurationSeconds: 3600)
        let tuesdayOnce = TestTask(
            repeatRule: .once,
            hour: 8,
            minute: 30,
            oneOffDate: date(2026, 3, 10, 8, 30),
            effectiveDurationSeconds: 0
        )
        let wednesdayOnce = TestTask(
            repeatRule: .once,
            hour: 8,
            minute: 30,
            oneOffDate: date(2026, 3, 11, 8, 30),
            effectiveDurationSeconds: 0
        )

        XCTAssertEqual(ScheduleEngine.conflictingTasks(for: tuesdayOnce, against: [recurring], calendar: calendar).map(\.id), [recurring.id])
        XCTAssertTrue(ScheduleEngine.conflictingTasks(for: wednesdayOnce, against: [recurring], calendar: calendar).isEmpty)
    }

    func testOnceVersusOnceOverlap() {
        let first = TestTask(
            repeatRule: .once,
            hour: 10,
            minute: 0,
            oneOffDate: date(2026, 3, 10, 10, 0),
            effectiveDurationSeconds: 3600
        )
        let overlapping = TestTask(
            repeatRule: .once,
            hour: 10,
            minute: 45,
            oneOffDate: date(2026, 3, 10, 10, 45),
            effectiveDurationSeconds: 0
        )
        let later = TestTask(
            repeatRule: .once,
            hour: 11,
            minute: 1,
            oneOffDate: date(2026, 3, 10, 11, 1),
            effectiveDurationSeconds: 0
        )

        XCTAssertEqual(ScheduleEngine.conflictingTasks(for: overlapping, against: [first], calendar: calendar).map(\.id), [first.id])
        XCTAssertTrue(ScheduleEngine.conflictingTasks(for: later, against: [first], calendar: calendar).isEmpty)
    }

    func testIneligibleTasksAreIgnored() {
        let candidate = TestTask(repeatRule: .daily, hour: 8, minute: 0)
        let disabled = TestTask(repeatRule: .daily, hour: 8, minute: 0, isEnabled: false)
        let emptyWeekly = TestTask(repeatRule: .weekly, hour: 8, minute: 0, weekdays: [])
        let nilOnce = TestTask(repeatRule: .once, hour: 8, minute: 0, oneOffDate: nil)

        XCTAssertTrue(ScheduleEngine.conflictingTasks(for: candidate, against: [candidate, disabled, emptyWeekly, nilOnce], calendar: calendar).isEmpty)

        let disabledCandidate = TestTask(repeatRule: .daily, hour: 8, minute: 0, isEnabled: false)
        let other = TestTask(repeatRule: .daily, hour: 8, minute: 0)
        XCTAssertTrue(ScheduleEngine.conflictingTasks(for: disabledCandidate, against: [other], calendar: calendar).isEmpty)
    }

    // MARK: - Suggested next start

    func testSuggestedNextStartRecurringJumpsPastConflictingRoute() {
        let candidate = TestTask(repeatRule: .daily, hour: 8, minute: 30)
        let route = TestTask(repeatRule: .daily, hour: 8, minute: 0, effectiveDurationSeconds: 3600)

        let suggestion = ScheduleEngine.suggestedNextStart(for: candidate, against: [route], calendar: calendar)
        XCTAssertEqual(suggestion?.hour, 9)
        XCTAssertEqual(suggestion?.minute, 1)
        XCTAssertNil(suggestion?.oneOffDate)
    }

    func testSuggestedNextStartWithoutConflictKeepsOriginalTime() {
        let candidate = TestTask(repeatRule: .daily, hour: 8, minute: 30)
        let other = TestTask(repeatRule: .daily, hour: 10, minute: 0, effectiveDurationSeconds: 3600)

        let suggestion = ScheduleEngine.suggestedNextStart(for: candidate, against: [other], calendar: calendar)
        XCTAssertEqual(suggestion?.hour, 8)
        XCTAssertEqual(suggestion?.minute, 30)
        XCTAssertNil(suggestion?.oneOffDate)
    }

    func testSuggestedNextStartOneOffJumpsAfterConflictEnd() {
        let candidate = TestTask(
            repeatRule: .once,
            hour: 10,
            minute: 0,
            oneOffDate: date(2026, 3, 10, 10, 0),
            effectiveDurationSeconds: 3600
        )
        let existing = TestTask(
            repeatRule: .once,
            hour: 10,
            minute: 0,
            oneOffDate: date(2026, 3, 10, 10, 0),
            effectiveDurationSeconds: 3600
        )

        let suggestion = ScheduleEngine.suggestedNextStart(for: candidate, against: [existing], calendar: calendar)
        XCTAssertEqual(suggestion?.hour, 11)
        XCTAssertEqual(suggestion?.minute, 1)
        XCTAssertEqual(suggestion?.oneOffDate, date(2026, 3, 10, 11, 1))
    }

    func testSuggestedNextStartDisabledCandidateReturnsUnchanged() {
        let oneOff = date(2026, 3, 10, 10, 0)
        let candidate = TestTask(repeatRule: .once, hour: 10, minute: 0, oneOffDate: oneOff, isEnabled: false)
        let existing = TestTask(repeatRule: .daily, hour: 10, minute: 0, effectiveDurationSeconds: 3600)

        let suggestion = ScheduleEngine.suggestedNextStart(for: candidate, against: [existing], calendar: calendar)
        XCTAssertEqual(suggestion?.hour, 10)
        XCTAssertEqual(suggestion?.minute, 0)
        XCTAssertEqual(suggestion?.oneOffDate, oneOff)
    }
}
