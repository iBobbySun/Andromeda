import CoreLocation
import XCTest
@testable import AndromedaCore

final class RouteCoreTests: XCTestCase {

    private struct VectorFile: Decodable {
        let routes: [String: [Point]]
        let routeTotals: [String: Double]
        let cases: [VectorCase]
        let speedCases: [SpeedCase]
    }

    private struct Point: Decodable {
        let latitude: Double
        let longitude: Double
    }

    private struct VectorCase: Decodable {
        struct Expected: Decodable {
            let latitude: Double
            let longitude: Double
            let progress: Double
            let finished: Bool
        }
        let name: String
        let route: String
        let targetDistance: Double
        let expected: Expected
    }

    private struct SpeedCase: Decodable {
        let mode: String
        let multiplier: Double
        let expectedBaseSpeed: Double
        let expectedEffectiveSpeed: Double
    }

    private func loadVectors() throws -> VectorFile {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // AndromedaCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // AndromedaCore
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("TestVectors/route_interpolation.json")
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(VectorFile.self, from: data)
    }

    private func coords(_ points: [Point]) -> [CLLocationCoordinate2D] {
        points.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
    }

    // MARK: - Shared vectors

    func testRouteTotalsMatchSharedVectors() throws {
        let file = try loadVectors()
        for (name, points) in file.routes {
            let total = RouteInterpolator.totalDistance(of: coords(points))
            let expected = try XCTUnwrap(file.routeTotals[name])
            XCTAssertEqual(total, expected, accuracy: 1e-6, name)
        }
    }

    func testPositionMatchesSharedVectors() throws {
        let file = try loadVectors()
        XCTAssertFalse(file.cases.isEmpty)
        for vector in file.cases {
            let route = coords(try XCTUnwrap(file.routes[vector.route], vector.name))
            let position = RouteInterpolator.position(atDistance: vector.targetDistance, along: route)
            XCTAssertEqual(position.latitude, vector.expected.latitude, accuracy: 1e-9, vector.name)
            XCTAssertEqual(position.longitude, vector.expected.longitude, accuracy: 1e-9, vector.name)
            XCTAssertEqual(position.progress, vector.expected.progress, accuracy: 1e-9, vector.name)
            XCTAssertEqual(position.finished, vector.expected.finished, vector.name)
        }
    }

    func testSpeedModelMatchesSharedVectors() throws {
        let file = try loadVectors()
        XCTAssertFalse(file.speedCases.isEmpty)
        for vector in file.speedCases {
            let mode = try XCTUnwrap(TravelMode(rawValue: vector.mode), vector.mode)
            XCTAssertEqual(mode.speed, vector.expectedBaseSpeed, accuracy: 1e-9, vector.mode)
            let effective = SpeedModel.effectiveSpeed(mode: mode, speedMultiplier: vector.multiplier)
            XCTAssertEqual(effective, vector.expectedEffectiveSpeed, accuracy: 1e-9, vector.mode)
        }
    }

    // MARK: - Speed model

    func testClampedMultiplier() {
        XCTAssertEqual(SpeedModel.clampedMultiplier(0.01), 0.1)
        XCTAssertEqual(SpeedModel.clampedMultiplier(1.0), 1.0)
        XCTAssertEqual(SpeedModel.clampedMultiplier(50), 10.0)
    }

    // MARK: - Pre-sampled playback

    func testInterpolateRouteSamplesByStepDistance() {
        let route = [
            CLLocationCoordinate2D(latitude: 39.9000, longitude: 116.4000),
            CLLocationCoordinate2D(latitude: 39.9100, longitude: 116.4100),
        ]
        let total = RouteInterpolator.totalDistance(of: route)
        let speed = 100.0
        let interval = 1.0
        let points = RouteInterpolator.interpolateRoute(coords: route, speed: speed, interval: interval)

        let expectedSamples = Int(floor(total / (speed * interval)))
        XCTAssertEqual(points.count, 1 + expectedSamples + 1)
        XCTAssertEqual(points.first?.latitude ?? 0, route[0].latitude, accuracy: 1e-12)
        XCTAssertEqual(points.last?.latitude ?? 0, route[1].latitude, accuracy: 1e-12)
        if expectedSamples >= 1 {
            let firstSample = RouteInterpolator.position(atDistance: speed * interval, along: route)
            XCTAssertEqual(points[1].latitude, firstSample.latitude, accuracy: 1e-9)
            XCTAssertEqual(points[1].longitude, firstSample.longitude, accuracy: 1e-9)
        }
    }

    func testInterpolateRouteDegenerateInputs() {
        let single = [CLLocationCoordinate2D(latitude: 1, longitude: 2)]
        XCTAssertEqual(RouteInterpolator.interpolateRoute(coords: single, speed: 100, interval: 1).count, 1)

        let same = [
            CLLocationCoordinate2D(latitude: 1, longitude: 2),
            CLLocationCoordinate2D(latitude: 1, longitude: 2),
        ]
        let result = RouteInterpolator.interpolateRoute(coords: same, speed: 100, interval: 1)
        XCTAssertEqual(result.count, 2)
    }

    // MARK: - Douglas-Peucker

    func testDouglasPeuckerRemovesCollinearPointWithinTolerance() {
        let start = CLLocationCoordinate2D(latitude: 0, longitude: 0)
        let onLine = CLLocationCoordinate2D(latitude: 0, longitude: 0.005)
        let end = CLLocationCoordinate2D(latitude: 0, longitude: 0.01)
        let simplified = DouglasPeucker.simplify([start, onLine, end], toleranceMeters: 1.5)
        XCTAssertEqual(simplified.count, 2)
        XCTAssertEqual(simplified.first?.longitude ?? -1, 0, accuracy: 1e-12)
        XCTAssertEqual(simplified.last?.longitude ?? -1, 0.01, accuracy: 1e-12)
    }

    func testDouglasPeuckerKeepsDeviationBeyondTolerance() {
        let start = CLLocationCoordinate2D(latitude: 0, longitude: 0)
        // ~11.1 m north of the start-end line.
        let bump = CLLocationCoordinate2D(latitude: 0.0001, longitude: 0.005)
        let end = CLLocationCoordinate2D(latitude: 0, longitude: 0.01)

        let kept = DouglasPeucker.simplify([start, bump, end], toleranceMeters: 1.5)
        XCTAssertEqual(kept.count, 3)

        let removed = DouglasPeucker.simplify([start, bump, end], toleranceMeters: 20)
        XCTAssertEqual(removed.count, 2)
    }

    func testDouglasPeuckerLeavesShortPolylinesUnchanged() {
        let a = CLLocationCoordinate2D(latitude: 0, longitude: 0)
        let b = CLLocationCoordinate2D(latitude: 1, longitude: 1)
        let single = DouglasPeucker.simplify([a], toleranceMeters: 1.5)
        XCTAssertEqual(single.count, 1)
        XCTAssertEqual(single[0].latitude, 0, accuracy: 1e-12)
        XCTAssertEqual(single[0].longitude, 0, accuracy: 1e-12)

        let pair = DouglasPeucker.simplify([a, b], toleranceMeters: 1.5)
        XCTAssertEqual(pair.count, 2)
        XCTAssertEqual(pair[0].latitude, a.latitude, accuracy: 1e-12)
        XCTAssertEqual(pair[0].longitude, a.longitude, accuracy: 1e-12)
        XCTAssertEqual(pair[1].latitude, b.latitude, accuracy: 1e-12)
        XCTAssertEqual(pair[1].longitude, b.longitude, accuracy: 1e-12)
    }

    func testPositionIgnoresMismatchedPrecomputedCumulativeDistances() {
        let route = [
            CLLocationCoordinate2D(latitude: 39.9000, longitude: 116.4000),
            CLLocationCoordinate2D(latitude: 39.9050, longitude: 116.4050),
            CLLocationCoordinate2D(latitude: 39.9100, longitude: 116.4100),
        ]
        let expected = RouteInterpolator.position(atDistance: 300, along: route, cumulativeDistances: nil)
        let actual = RouteInterpolator.position(atDistance: 300, along: route, cumulativeDistances: [0])
        XCTAssertEqual(actual.latitude, expected.latitude, accuracy: 1e-12)
        XCTAssertEqual(actual.longitude, expected.longitude, accuracy: 1e-12)
        XCTAssertEqual(actual.progress, expected.progress, accuracy: 1e-12)
        XCTAssertEqual(actual.finished, expected.finished)
    }
}
