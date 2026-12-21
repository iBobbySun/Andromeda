import CoreLocation
import XCTest
@testable import AndromedaCore

final class CoordTransformTests: XCTestCase {

    private func coord(_ lat: Double, _ lon: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }

    private func assertClose(
        _ lhs: CLLocationCoordinate2D,
        _ rhs: CLLocationCoordinate2D,
        accuracy: Double = 1e-5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(lhs.latitude, rhs.latitude, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(lhs.longitude, rhs.longitude, accuracy: accuracy, file: file, line: line)
    }

    // MARK: - Mainland boundary

    func testMainlandChinaDetection() {
        // Mainland cities
        XCTAssertTrue(CoordTransform.isInMainlandChina(coord(39.9042, 116.4074)), "Beijing")
        XCTAssertTrue(CoordTransform.isInMainlandChina(coord(31.2304, 121.4737)), "Shanghai")
        XCTAssertTrue(CoordTransform.isInMainlandChina(coord(43.8256, 87.6168)), "Urumqi")
        XCTAssertTrue(CoordTransform.isInMainlandChina(coord(22.5431, 114.0579)), "Shenzhen")
        XCTAssertTrue(CoordTransform.isInMainlandChina(coord(20.0440, 110.1990)), "Haikou")

        // Excluded regions
        XCTAssertFalse(CoordTransform.isInMainlandChina(coord(22.3193, 114.1694)), "Hong Kong")
        XCTAssertFalse(CoordTransform.isInMainlandChina(coord(22.1987, 113.5439)), "Macau")
        XCTAssertFalse(CoordTransform.isInMainlandChina(coord(25.0330, 121.5654)), "Taipei")

        // Overseas
        XCTAssertFalse(CoordTransform.isInMainlandChina(coord(35.6762, 139.6503)), "Tokyo")
        XCTAssertFalse(CoordTransform.isInMainlandChina(coord(37.5665, 126.9780)), "Seoul")
        XCTAssertFalse(CoordTransform.isInMainlandChina(coord(40.7128, -74.0060)), "New York")
        XCTAssertFalse(CoordTransform.isInMainlandChina(coord(51.5074, -0.1278)), "London")
    }

    func testIsOutOfChinaIsInverseOfMainland() {
        XCTAssertFalse(CoordTransform.isOutOfChina(coord(39.9042, 116.4074)))
        XCTAssertTrue(CoordTransform.isOutOfChina(coord(35.6762, 139.6503)))
    }

    // MARK: - Mode semantics

    func testShouldApplyChinaCorrectionModes() {
        let beijing = coord(39.9042, 116.4074)
        let tokyo = coord(35.6762, 139.6503)

        XCTAssertTrue(CoordTransform.shouldApplyChinaCorrection(for: beijing, mode: .auto))
        XCTAssertFalse(CoordTransform.shouldApplyChinaCorrection(for: tokyo, mode: .auto))
        XCTAssertFalse(CoordTransform.shouldApplyChinaCorrection(for: beijing, mode: .off))
        XCTAssertFalse(CoordTransform.shouldApplyChinaCorrection(for: tokyo, mode: .off))
        XCTAssertTrue(CoordTransform.shouldApplyChinaCorrection(for: beijing, mode: .always))
        XCTAssertTrue(CoordTransform.shouldApplyChinaCorrection(for: tokyo, mode: .always))
    }

    func testDefaultModeIsAuto() {
        let beijing = coord(39.9042, 116.4074)
        assertClose(
            CoordTransform.mapToWgs84(beijing),
            CoordTransform.mapToWgs84(beijing, mode: .auto)
        )
        assertClose(
            CoordTransform.wgs84ToMap(beijing),
            CoordTransform.wgs84ToMap(beijing, mode: .auto)
        )
    }

    // MARK: - Overseas zero offset

    func testOverseasCoordinatesAreUnchangedInAutoMode() {
        let tokyo = coord(35.6762, 139.6503)
        assertClose(CoordTransform.mapToWgs84(tokyo), tokyo, accuracy: 0)
        assertClose(CoordTransform.wgs84ToMap(tokyo), tokyo, accuracy: 0)
        assertClose(CoordTransform.wgs84ToGcj02(tokyo), tokyo, accuracy: 0)
        assertClose(CoordTransform.gcj02ToWgs84(tokyo), tokyo, accuracy: 0)
        assertClose(CoordTransform.wgs84ToBd09(tokyo), tokyo, accuracy: 0)
        assertClose(CoordTransform.bd09ToWgs84(tokyo), tokyo, accuracy: 0)
    }

    func testOffModeNeverAppliesCorrection() {
        let beijing = coord(39.9042, 116.4074)
        assertClose(CoordTransform.mapToWgs84(beijing, mode: .off), beijing, accuracy: 0)
        assertClose(CoordTransform.wgs84ToMap(beijing, mode: .off), beijing, accuracy: 0)
    }

    func testAlwaysModeAppliesCorrectionOverseas() {
        let tokyo = coord(35.6762, 139.6503)
        let mapped = CoordTransform.wgs84ToMap(tokyo, mode: .always)
        let delta = hypot(mapped.latitude - tokyo.latitude, mapped.longitude - tokyo.longitude)
        XCTAssertGreaterThan(delta, 1e-4)
    }

    // MARK: - Mainland offset and round trips

    func testMainlandMapAndWgsRoundTrip() {
        let beijing = coord(39.9042, 116.4074)
        let gcj = CoordTransform.wgs84ToGcj02(beijing)
        let offsetMeters = CLLocation(latitude: beijing.latitude, longitude: beijing.longitude)
            .distance(from: CLLocation(latitude: gcj.latitude, longitude: gcj.longitude))
        XCTAssertGreaterThan(offsetMeters, 100.0)

        let back = CoordTransform.gcj02ToWgs84(gcj)
        assertClose(back, beijing)

        let backFromMap = CoordTransform.mapToWgs84(CoordTransform.wgs84ToMap(beijing))
        assertClose(backFromMap, beijing)
    }

    func testBd09RoundTrip() {
        let shanghai = coord(31.2304, 121.4737)
        let bd = CoordTransform.wgs84ToBd09(shanghai)
        let back = CoordTransform.bd09ToWgs84(bd)
        assertClose(back, shanghai)

        let gcj = CoordTransform.gcj02ToBd09(CoordTransform.wgs84ToGcj02(shanghai))
        let backToGcj = CoordTransform.bd09ToGcj02(gcj)
        assertClose(backToGcj, CoordTransform.wgs84ToGcj02(shanghai))
    }

    func testToWgs84FromCoordinateSystems() {
        let beijing = coord(39.9042, 116.4074)
        let gcj = CoordTransform.wgs84ToGcj02(beijing)
        let bd = CoordTransform.wgs84ToBd09(beijing)

        assertClose(CoordTransform.toWgs84(beijing, from: .wgs84), beijing, accuracy: 0)
        assertClose(CoordTransform.toWgs84(gcj, from: .gcj02), beijing)
        assertClose(CoordTransform.toWgs84(bd, from: .bd09), beijing)
    }

    // MARK: - Coordinate string parsing

    func testParseCoordinateStringValidFormats() {
        let comma = CoordTransform.parseCoordinateString("39.9042, 116.4074")
        XCTAssertEqual(comma?.lat ?? 0, 39.9042, accuracy: 1e-9)
        XCTAssertEqual(comma?.lon ?? 0, 116.4074, accuracy: 1e-9)

        let fullWidth = CoordTransform.parseCoordinateString("39.9042，116.4074")
        XCTAssertEqual(fullWidth?.lat ?? 0, 39.9042, accuracy: 1e-9)
        XCTAssertEqual(fullWidth?.lon ?? 0, 116.4074, accuracy: 1e-9)

        let spaces = CoordTransform.parseCoordinateString("  39.9042   116.4074 ")
        XCTAssertEqual(spaces?.lat ?? 0, 39.9042, accuracy: 1e-9)
        XCTAssertEqual(spaces?.lon ?? 0, 116.4074, accuracy: 1e-9)

        let parens = CoordTransform.parseCoordinateString("(39.9042, 116.4074)")
        XCTAssertEqual(parens?.lat ?? 0, 39.9042, accuracy: 1e-9)
        XCTAssertEqual(parens?.lon ?? 0, 116.4074, accuracy: 1e-9)

        let negative = CoordTransform.parseCoordinateString("-33.8688, 151.2093")
        XCTAssertEqual(negative?.lat ?? 0, -33.8688, accuracy: 1e-9)
        XCTAssertEqual(negative?.lon ?? 0, 151.2093, accuracy: 1e-9)
    }

    func testParseCoordinateStringInvalidFormats() {
        XCTAssertNil(CoordTransform.parseCoordinateString(""))
        XCTAssertNil(CoordTransform.parseCoordinateString("39.9042"))
        XCTAssertNil(CoordTransform.parseCoordinateString("39.9042, 116.4074, 10"))
        XCTAssertNil(CoordTransform.parseCoordinateString("abc, 116.4074"))
        XCTAssertNil(CoordTransform.parseCoordinateString("91.0, 116.4074"))
        XCTAssertNil(CoordTransform.parseCoordinateString("39.9042, 181.0"))
    }
}
