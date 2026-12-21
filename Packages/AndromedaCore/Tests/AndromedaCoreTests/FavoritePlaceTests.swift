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
}
