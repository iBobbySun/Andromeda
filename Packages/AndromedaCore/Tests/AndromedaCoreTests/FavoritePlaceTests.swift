import Foundation
import XCTest
@testable import AndromedaCore

final class FavoritePlaceTests: XCTestCase {

    func testLegacyDictionaryFormatIsFrozen() {
        let place = FavoritePlace(name: "Home", latitude: 39.9042, longitude: 116.4074)
        let dict = place.legacyDictionary

        XCTAssertEqual(Set(dict.keys), ["name", "lat", "long"])
        XCTAssertEqual(dict["name"] as? String, "Home")
        XCTAssertEqual(dict["lat"] as? Double, 39.9042)
        XCTAssertEqual(dict["long"] as? Double, 116.4074)
    }

    func testDecodesLegacyDictionariesAndSkipsInvalidEntries() {
        let legacy: [[String: Any]] = [
            ["name": "Home", "lat": 39.9042, "long": 116.4074],
            ["name": "MissingLong", "lat": 1.0],
            ["lat": 2.0, "long": 3.0],
            ["name": "WrongTypes", "lat": "1.0", "long": "2.0"],
            ["name": "Work", "lat": -33.8688, "long": 151.2093],
        ]

        let places = FavoritePlace.decodeLegacyArray(legacy)
        XCTAssertEqual(places.count, 2)
        XCTAssertEqual(places[0], FavoritePlace(name: "Home", latitude: 39.9042, longitude: 116.4074))
        XCTAssertEqual(places[1], FavoritePlace(name: "Work", latitude: -33.8688, longitude: 151.2093))
    }

    func testEncodeDecodeRoundTrip() {
        let places = [
            FavoritePlace(name: "Home", latitude: 39.9042, longitude: 116.4074),
            FavoritePlace(name: "Office", latitude: 31.2304, longitude: 121.4737),
        ]
        let encoded = FavoritePlace.encodeLegacyArray(places)
        XCTAssertEqual(FavoritePlace.decodeLegacyArray(encoded), places)
    }

    /// Mirrors the share extension's BookMarkRetrieve / save logic: it reads
    /// `defaults.array(forKey: "bookmarks") as? [[String: Any]]` and expects
    /// `name` as String, `lat` and `long` as Double.
    func testEncodedPlacesRemainReadableThroughUserDefaultsLikeShareExtension() {
        let suiteName = "andromeda.tests.favorites.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            XCTFail("Unable to create test UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let places = [
            FavoritePlace(name: "Home", latitude: 39.9042, longitude: 116.4074),
            FavoritePlace(name: "Pinned", latitude: 0.0, longitude: 0.0),
        ]
        defaults.set(FavoritePlace.encodeLegacyArray(places), forKey: "bookmarks")

        // Same extraction as ActionViewController.BookMarkRetrieve()
        let retrieved = defaults.array(forKey: "bookmarks") as? [[String: Any]]
        XCTAssertNotNil(retrieved)
        XCTAssertEqual(retrieved?.count, 2)

        let parsed = retrieved?.compactMap { dict -> (String, Double, Double)? in
            guard let name = dict["name"] as? String,
                  let lat = dict["lat"] as? Double,
                  let long = dict["long"] as? Double else { return nil }
            return (name, lat, long)
        } ?? []
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed[0].0, "Home")
        XCTAssertEqual(parsed[0].1, 39.9042)
        XCTAssertEqual(parsed[0].2, 116.4074)
        XCTAssertEqual(parsed[1].0, "Pinned")
        XCTAssertEqual(parsed[1].1, 0.0)
        XCTAssertEqual(parsed[1].2, 0.0)

        // Appending through the extension's dictionary path must stay decodable.
        var appended = retrieved ?? []
        appended.append(["name": "From Extension", "lat": 31.2304, "long": 121.4737])
        defaults.set(appended, forKey: "bookmarks")

        let afterExtension = defaults.array(forKey: "bookmarks") as? [[String: Any]] ?? []
        let decoded = FavoritePlace.decodeLegacyArray(afterExtension)
        XCTAssertEqual(decoded.count, 3)
        XCTAssertEqual(decoded[2], FavoritePlace(name: "From Extension", latitude: 31.2304, longitude: 121.4737))
    }

    func testUpdatingDeletingAndMovingPreserveMalformedEntriesWithoutIndexShift() throws {
        let raw: [[String: Any]] = [
            ["lat": 1.0, "long": 2.0], // malformed: missing name (slot 0)
            ["name": "A", "lat": 10.0, "long": 20.0], // valid index 0 (slot 1)
            ["name": "Bad", "lat": "x", "long": 0.0], // malformed: wrong type (slot 2)
            ["name": "B", "lat": 30.0, "long": 40.0], // valid index 1 (slot 3)
            ["name": "C", "lat": 50.0, "long": 60.0], // valid index 2 (slot 4)
        ]

        XCTAssertEqual(FavoritePlace.validRawIndices(in: raw), [1, 3, 4])

        // Update valid index 1 ("B") -> must overwrite slot 3, not slot 1.
        let updatedPlace = FavoritePlace(name: "B2", latitude: 31.0, longitude: 41.0)
        let updated = try XCTUnwrap(FavoritePlace.updatingLegacyArray(raw, atValidIndex: 1, with: updatedPlace))
        XCTAssertEqual(updated.count, 5)
        XCTAssertNil(updated[0]["name"])
        XCTAssertEqual(updated[1]["name"] as? String, "A")
        XCTAssertEqual(updated[2]["lat"] as? String, "x")
        XCTAssertEqual(updated[3]["name"] as? String, "B2")
        XCTAssertEqual(updated[4]["name"] as? String, "C")
        XCTAssertNil(FavoritePlace.updatingLegacyArray(raw, atValidIndex: 3, with: updatedPlace))

        // Delete valid index 0 ("A") -> must delete slot 1, leaving malformed slot 0 intact.
        let deleted = try XCTUnwrap(FavoritePlace.deletingFromLegacyArray(raw, atValidIndex: 0))
        XCTAssertEqual(deleted.count, 4)
        XCTAssertNil(deleted[0]["name"])
        XCTAssertEqual(deleted[1]["lat"] as? String, "x")
        XCTAssertEqual(FavoritePlace.decodeLegacyArray(deleted), [
            FavoritePlace(name: "B", latitude: 30.0, longitude: 40.0),
            FavoritePlace(name: "C", latitude: 50.0, longitude: 60.0),
        ])
        XCTAssertNil(FavoritePlace.deletingFromLegacyArray(raw, atValidIndex: -1))

        // Move valid index 2 ("C") to front (destination 0) -> valid slots [1, 3, 4] become C, A, B.
        let moved = try XCTUnwrap(FavoritePlace.movingInLegacyArray(raw, fromValidOffsets: IndexSet(integer: 2), toValidOffset: 0))
        XCTAssertEqual(moved.count, 5)
        XCTAssertNil(moved[0]["name"])
        XCTAssertEqual(moved[1]["name"] as? String, "C")
        XCTAssertEqual(moved[2]["lat"] as? String, "x")
        XCTAssertEqual(moved[3]["name"] as? String, "A")
        XCTAssertEqual(moved[4]["name"] as? String, "B")

        // Move valid index 0 ("A") to end (destination 3) -> B, C, A.
        let movedDown = try XCTUnwrap(FavoritePlace.movingInLegacyArray(raw, fromValidOffsets: IndexSet(integer: 0), toValidOffset: 3))
        XCTAssertEqual(FavoritePlace.decodeLegacyArray(movedDown).map(\.name), ["B", "C", "A"])
        XCTAssertNil(movedDown[0]["name"])
        XCTAssertEqual(movedDown[2]["lat"] as? String, "x")
    }
}
