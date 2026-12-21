import CoreLocation
import XCTest
@testable import AndromedaCore

final class BatchImportParserTests: XCTestCase {

    private var calendar: Calendar = {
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

    private var now: Date { date(2026, 3, 10, 9, 0) }

    private let favorites = [
        BatchImportFavorite(name: "家", latitude: 31.2300, longitude: 121.4700),
        BatchImportFavorite(name: "公司", latitude: 39.9042, longitude: 116.4074),
    ]

    private func parse(
        _ text: String,
        favorites: [BatchImportFavorite]? = nil,
        defaultCRS: CoordinateSystem = .wgs84
    ) -> [ParsedBatchLine] {
        BatchImportParser.parse(
            text: text,
            favorites: favorites ?? self.favorites,
            defaultCRS: defaultCRS,
            now: now,
            calendar: calendar
        )
    }

    private func errors(in line: ParsedBatchLine) -> [BatchImportError] {
        line.issues.filter { $0.severity == .error }.map(\.error)
    }

    // MARK: - Locations

    func testParsesLocationFromFavoriteWithCommentsAndBlankLines() throws {
        let lines = parse("""
        # comment
        // another comment

        定位 | 08:30 | 每天 | 家 | Morning
        location | 09:00 | weekdays | 39.9042, 116.4074
        """)

        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[0].lineNumber, 4)
        XCTAssertEqual(lines[0].issues, [])
        let first = try XCTUnwrap(lines[0].task)
        XCTAssertEqual(first.action, .setLocation)
        XCTAssertEqual(first.name, "Morning")
        XCTAssertEqual(first.hour, 8)
        XCTAssertEqual(first.minute, 30)
        XCTAssertEqual(first.repeatRule, .daily)
        XCTAssertEqual(first.weekdays, [2, 3, 4, 5, 6])
        XCTAssertEqual(first.latitude, 31.2300, accuracy: 1e-9)
        XCTAssertEqual(first.longitude, 121.4700, accuracy: 1e-9)
        XCTAssertFalse(lines[0].needsRouteCalculation)

        let second = try XCTUnwrap(lines[1].task)
        XCTAssertEqual(second.repeatRule, .weekly)
        XCTAssertEqual(second.weekdays, [2, 3, 4, 5, 6])
        XCTAssertEqual(second.name, "39.90420, 116.40740")
        XCTAssertEqual(second.latitude, 39.9042, accuracy: 1e-9)
        XCTAssertEqual(second.longitude, 116.4074, accuracy: 1e-9)
    }

    func testFullWidthSeparatorAndWeekdayList() throws {
        let lines = parse("定位｜07:15｜周一,周三,周五｜家")
        let task = try XCTUnwrap(lines.first?.task)
        XCTAssertEqual(task.hour, 7)
        XCTAssertEqual(task.minute, 15)
        XCTAssertEqual(task.repeatRule, .weekly)
        XCTAssertEqual(task.weekdays, [2, 4, 6])
        XCTAssertEqual(task.name, "家")
    }

    func testWeekendAndWeekdayAliases() throws {
        XCTAssertEqual(parse("定位 | 08:00 | 周末 | 家").first?.task?.weekdays, [1, 7])
        XCTAssertEqual(parse("定位 | 08:00 | Sun,tue | 家").first?.task?.weekdays, [1, 3])
        XCTAssertEqual(parse("定位 | 08:00 | 工作日 | 家").first?.task?.weekdays, [2, 3, 4, 5, 6])
    }

    func testOneOffDateInFutureAndPast() throws {
        let future = try XCTUnwrap(parse("定位 | 08:00 | 2026-03-11 | 家").first)
        XCTAssertEqual(future.issues, [])
        XCTAssertEqual(future.task?.repeatRule, .once)
        XCTAssertEqual(future.task?.oneOffDate, date(2026, 3, 11, 8, 0))

        let past = try XCTUnwrap(parse("定位 | 08:00 | 2026-03-01 | 家").first)
        XCTAssertEqual(past.task, nil)
        XCTAssertEqual(errors(in: past), [.oneOffTimeInPast(dateText: "2026-03-01", hour: 8, minute: 0)])
    }

    func testCoordinatePrefixOverridesDefaultCRS() throws {
        let rawCoord = CLLocationCoordinate2D(latitude: 39.9042, longitude: 116.4074)

        let lines = parse("""
        定位 | 08:00 | daily | 39.9042,116.4074
        定位 | 08:00 | daily | wgs84:39.9042,116.4074
        定位 | 08:00 | daily | bd09:39.9042,116.4074
        """, defaultCRS: .gcj02)

        let implicit = try XCTUnwrap(lines[0].task)
        let expectedGcj = CoordTransform.toWgs84(rawCoord, from: .gcj02)
        XCTAssertEqual(implicit.latitude, expectedGcj.latitude, accuracy: 1e-9)
        XCTAssertEqual(implicit.longitude, expectedGcj.longitude, accuracy: 1e-9)

        let explicitWgs = try XCTUnwrap(lines[1].task)
        XCTAssertEqual(explicitWgs.latitude, rawCoord.latitude, accuracy: 1e-9)
        XCTAssertEqual(explicitWgs.longitude, rawCoord.longitude, accuracy: 1e-9)

        let explicitBd = try XCTUnwrap(lines[2].task)
        let expectedBd = CoordTransform.toWgs84(rawCoord, from: .bd09)
        XCTAssertEqual(explicitBd.latitude, expectedBd.latitude, accuracy: 1e-9)
        XCTAssertEqual(explicitBd.longitude, expectedBd.longitude, accuracy: 1e-9)
    }

    func testDuplicateFavoriteNamesProduceWarning() throws {
        let dupFavorites = [
            BatchImportFavorite(name: "家", latitude: 31.2300, longitude: 121.4700),
            BatchImportFavorite(name: "家", latitude: 39.9042, longitude: 116.4074),
        ]
        let line = try XCTUnwrap(parse("定位 | 08:00 | daily | 家", favorites: dupFavorites).first)
        XCTAssertFalse(line.hasErrors)
        XCTAssertTrue(line.hasWarnings)
        XCTAssertEqual(line.issues, [BatchImportIssue(severity: .warning, error: .multipleFavoritesNamed("家"))])
        XCTAssertEqual(line.task?.latitude ?? 0, 31.2300, accuracy: 1e-9)
    }

    // MARK: - Routes

    func testParsesRouteTaskWithAllOptions() throws {
        let lines = parse("Route | 08:00 | Daily | 家 -> 公司 | Cycling | 1.5x | yes | Commute")
        let line = try XCTUnwrap(lines.first)
        XCTAssertEqual(line.issues, [])
        XCTAssertTrue(line.needsRouteCalculation)
        let task = try XCTUnwrap(line.task)
        XCTAssertEqual(task.action, .simulateRoute)
        XCTAssertEqual(task.name, "Commute")
        XCTAssertEqual(task.routeStartName, "家")
        XCTAssertEqual(task.routeStartLat ?? 0, 31.2300, accuracy: 1e-9)
        XCTAssertEqual(task.routeEndName, "公司")
        XCTAssertEqual(task.routeEndLat ?? 0, 39.9042, accuracy: 1e-9)
        XCTAssertEqual(task.routeTravelMode, .cycling)
        XCTAssertEqual(task.routeSpeedMultiplier ?? 0, 1.5, accuracy: 1e-9)
        XCTAssertTrue(task.stopOnArrival)
        XCTAssertEqual(task.latitude, 31.2300, accuracy: 1e-9)
        XCTAssertEqual(task.longitude, 121.4700, accuracy: 1e-9)
    }

    func testRouteDefaultsAndGeneratedName() throws {
        let lines = parse("轨迹 | 08:00 | 每天 | 39.9,116.4 → 39.91,116.41")
        let line = try XCTUnwrap(lines.first)
        XCTAssertEqual(line.issues, [])
        let task = try XCTUnwrap(line.task)
        XCTAssertEqual(task.routeTravelMode, .driving)
        XCTAssertEqual(task.routeSpeedMultiplier ?? 0, 1.0, accuracy: 1e-9)
        XCTAssertFalse(task.stopOnArrival)
        XCTAssertEqual(task.name, "39.90000, 116.40000 → 39.91000, 116.41000")
    }

    func testRouteNameIsNilWithoutCustomOrEndpointNames() throws {
        // Failed endpoint resolution leaves names nil and yields an error, so task is nil.
        let invalid = try XCTUnwrap(parse("Route | 08:00 | daily | missing -> 公司").first)
        XCTAssertNil(invalid.task)
        XCTAssertEqual(errors(in: invalid), [.locationNotFound("missing")])
    }

    func testRouteValidationErrors() {
        let samePlace = parse("Route | 08:00 | daily | 家 -> 家")
        XCTAssertEqual(errors(in: samePlace.first!), [.startAndEndTooClose])

        let badEndpoints = parse("Route | 08:00 | daily | 家")
        XCTAssertEqual(errors(in: badEndpoints.first!), [.invalidRouteEndpoints])

        let badMode = parse("Route | 08:00 | daily | 家 -> 公司 | teleport")
        XCTAssertEqual(errors(in: badMode.first!), [.invalidTravelMode("teleport")])

        let badSpeed = parse("Route | 08:00 | daily | 家 -> 公司 | Driving | 20x")
        XCTAssertEqual(errors(in: badSpeed.first!), [.invalidSpeedMultiplier("20x")])

        let badFlag = parse("Route | 08:00 | daily | 家 -> 公司 | Driving | 1.0 | maybe")
        XCTAssertEqual(errors(in: badFlag.first!), [.invalidStopOnArrivalFlag("maybe")])

        let tooFew = parse("Route | 08:00 | daily")
        XCTAssertEqual(errors(in: tooFew.first!), [.routeColumnCount])

        let tooMany = parse("Route | 08:00 | daily | 家 -> 公司 | Driving | 1.0 | No | Name | Extra")
        XCTAssertEqual(errors(in: tooMany.first!), [.routeColumnCount])
    }

    // MARK: - Stop tasks

    func testStopTaskNames() throws {
        let defaultStop = try XCTUnwrap(parse("停止 | 22:00 | 每天").first)
        XCTAssertEqual(defaultStop.issues, [])
        XCTAssertEqual(defaultStop.task?.action, .stopSimulation)
        XCTAssertNil(defaultStop.task?.name)

        let customStop = try XCTUnwrap(parse("Stop | 22:00 | daily | 睡前").first)
        XCTAssertEqual(customStop.task?.name, "睡前")
        XCTAssertFalse(customStop.needsRouteCalculation)

        let badStop = try XCTUnwrap(parse("Stop | 22:00 | daily | 睡前 | Extra").first)
        XCTAssertEqual(errors(in: badStop), [.stopColumnCount])
    }

    // MARK: - Syntax and validation errors

    func testGeneralSyntaxErrors() {
        XCTAssertEqual(errors(in: parse("Fly | 08:00 | daily | 家").first!), [.unknownTaskType("Fly")])
        XCTAssertEqual(errors(in: parse("定位 | 08:00").first!), [.missingColumns])
        XCTAssertEqual(errors(in: parse("定位 | 25:00 | daily | 家").first!), [.invalidTime("25:00")])
        XCTAssertEqual(errors(in: parse("定位 | 08:00 |  | 家").first!), [.emptyRepeatRule])
        XCTAssertEqual(errors(in: parse("定位 | 08:00 | 2026-13-01 | 家").first!), [.invalidDateFormat("2026-13-01")])
        XCTAssertEqual(errors(in: parse("定位 | 08:00 | 2026-02-30 | 家").first!), [.invalidCalendarDate("2026-02-30")])
        XCTAssertEqual(errors(in: parse("定位 | 08:00 | Funday | 家").first!), [.invalidRepeatRuleOrWeekday("Funday")])
        XCTAssertEqual(errors(in: parse("定位 | 08:00 | daily").first!), [.locationColumnCount])
        XCTAssertEqual(errors(in: parse("定位 | 08:00 | daily | 家 | Name | Extra").first!), [.locationColumnCount])
        XCTAssertEqual(errors(in: parse("定位 | 08:00 | daily | ").first!), [.locationEmpty])
        XCTAssertEqual(errors(in: parse("定位 | 08:00 | daily | 不存在").first!), [.locationNotFound("不存在")])
    }

    func testErrorsPreventTaskEmission() {
        let line = parse("定位 | 25:00 | daily | 家").first!
        XCTAssertNil(line.task)
        XCTAssertTrue(line.hasErrors)
        XCTAssertFalse(line.needsRouteCalculation)
    }
}
