import CoreLocation
import XCTest
@testable import AndromedaCore

final class GPXParserTests: XCTestCase {

    // MARK: - Track points

    func testParsesTrackPoints() {
        let gpx = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1">
          <trk>
            <name>Morning Run</name>
            <trkseg>
              <trkpt lat="39.9042" lon="116.4074"><ele>43.0</ele></trkpt>
              <trkpt lat="39.9050" lon="116.4080"></trkpt>
              <trkpt lat="39.9060" lon="116.4090"></trkpt>
            </trkseg>
          </trk>
        </gpx>
        """

        let result = GPXParser.parse(data: Data(gpx.utf8))
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.trackPoints.count, 3)
        XCTAssertEqual(result?.waypoints.count, 0)
        XCTAssertEqual(result?.isEmpty, false)
        XCTAssertEqual(result?.name, "GPX Route")

        let coords = result?.allCoordinates ?? []
        XCTAssertEqual(coords.count, 3)
        XCTAssertEqual(coords[0].latitude, 39.9042, accuracy: 1e-9)
        XCTAssertEqual(coords[0].longitude, 116.4074, accuracy: 1e-9)
        XCTAssertEqual(coords[2].latitude, 39.9060, accuracy: 1e-9)
        XCTAssertEqual(coords[2].longitude, 116.4090, accuracy: 1e-9)
    }

    func testParsesMultipleTrackSegments() {
        let gpx = """
        <gpx>
          <trk><trkseg>
            <trkpt lat="1.0" lon="2.0"/>
            <trkpt lat="1.1" lon="2.1"/>
          </trkseg></trk>
          <trk><trkseg>
            <trkpt lat="3.0" lon="4.0"/>
          </trkseg></trk>
        </gpx>
        """

        let result = GPXParser.parse(data: Data(gpx.utf8))
        XCTAssertEqual(result?.trackPoints.count, 3)
        XCTAssertEqual(result?.trackPoints[2].latitude ?? 0, 3.0, accuracy: 1e-9)
        XCTAssertEqual(result?.trackPoints[2].longitude ?? 0, 4.0, accuracy: 1e-9)
    }

    // MARK: - Waypoints and routes

    func testParsesWaypointsWithNameAndDescription() {
        let gpx = """
        <gpx>
          <wpt lat="31.2304" lon="121.4737">
            <name>People Square</name>
            <desc>Meeting point</desc>
          </wpt>
          <wpt lat="31.2400" lon="121.4900"/>
        </gpx>
        """

        let result = GPXParser.parse(data: Data(gpx.utf8))
        XCTAssertEqual(result?.waypoints.count, 2)
        XCTAssertEqual(result?.trackPoints.count, 0)
        XCTAssertEqual(result?.allCoordinates.count, 2)

        let first = result?.waypoints[0]
        XCTAssertEqual(first?.name, "People Square")
        XCTAssertEqual(first?.description, "Meeting point")
        XCTAssertEqual(first?.coordinate.latitude ?? 0, 31.2304, accuracy: 1e-9)
        XCTAssertEqual(first?.coordinate.longitude ?? 0, 121.4737, accuracy: 1e-9)

        let second = result?.waypoints[1]
        XCTAssertEqual(second?.name, "Waypoint 2")
    }

    func testTrackPointsTakePrecedenceOverWaypoints() {
        let gpx = """
        <gpx>
          <wpt lat="1.0" lon="1.0"><name>W</name></wpt>
          <trk><trkseg>
            <trkpt lat="2.0" lon="2.0"/>
            <trkpt lat="3.0" lon="3.0"/>
          </trkseg></trk>
        </gpx>
        """

        let result = GPXParser.parse(data: Data(gpx.utf8))
        XCTAssertEqual(result?.waypoints.count, 1)
        XCTAssertEqual(result?.trackPoints.count, 2)
        XCTAssertEqual(result?.allCoordinates.count, 2)
        XCTAssertEqual(result?.allCoordinates.first?.latitude ?? 0, 2.0, accuracy: 1e-9)
    }

    func testRoutePointsAreTreatedAsTrackPoints() {
        let gpx = """
        <gpx>
          <rte>
            <rtept lat="4.0" lon="5.0"/>
            <rtept lat="4.1" lon="5.1"/>
          </rte>
        </gpx>
        """

        let result = GPXParser.parse(data: Data(gpx.utf8))
        XCTAssertEqual(result?.trackPoints.count, 2)
        XCTAssertEqual(result?.allCoordinates.count, 2)
    }

    // MARK: - Empty and malformed input

    func testEmptyGPXIsEmpty() {
        let result = GPXParser.parse(data: Data("<gpx></gpx>".utf8))
        XCTAssertNotNil(result)
        XCTAssertEqual(result?.isEmpty, true)
        XCTAssertEqual(result?.allCoordinates.count, 0)
    }

    func testMalformedXMLReturnsNil() {
        let result = GPXParser.parse(data: Data("<gpx><trk><trkpt lat=\"1\" lon=\"2\"></gpx>".utf8))
        XCTAssertNil(result)
    }

    func testInvalidCoordinatesAreSkipped() {
        let gpx = """
        <gpx>
          <trk><trkseg>
            <trkpt lat="not-a-number" lon="2.0"/>
            <trkpt lat="1.0" lon="2.0"/>
          </trkseg></trk>
        </gpx>
        """

        let result = GPXParser.parse(data: Data(gpx.utf8))
        XCTAssertEqual(result?.trackPoints.count, 1)
    }

    // MARK: - File URL

    func testParseURLReadsFile() throws {
        let gpx = """
        <gpx><trk><trkseg>
          <trkpt lat="10.0" lon="20.0"/>
          <trkpt lat="10.1" lon="20.1"/>
        </trkseg></trk></gpx>
        """
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("andromeda-test-\(UUID().uuidString).gpx")
        try Data(gpx.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let result = GPXParser.parse(url: url)
        XCTAssertEqual(result?.trackPoints.count, 2)
    }

    func testParseMissingURLReturnsNil() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("andromeda-missing-\(UUID().uuidString).gpx")
        XCTAssertNil(GPXParser.parse(url: url))
    }
}
