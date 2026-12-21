//
//  FavoritePlace.swift
//  AndromedaCore
//
//  Strongly typed model for a saved place. The persisted representation is
//  frozen as dictionaries with "name", "lat" and "long" keys because the
//  Bookmark Location share extension reads and writes the App Group
//  UserDefaults "bookmarks" key directly.
//

import Foundation

public struct FavoritePlace: Equatable, Hashable {
    public var name: String
    public var latitude: Double
    public var longitude: Double

    public init(name: String, latitude: Double, longitude: Double) {
        self.name = name
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Legacy dictionary representation shared with the share extension.
    public var legacyDictionary: [String: Any] {
        ["name": name, "lat": latitude, "long": longitude]
    }

    public init?(legacyDictionary: [String: Any]) {
        guard let name = legacyDictionary["name"] as? String,
              let lat = legacyDictionary["lat"] as? Double,
              let long = legacyDictionary["long"] as? Double else {
            return nil
        }
        self.name = name
        self.latitude = lat
        self.longitude = long
    }

    public static func decodeLegacyArray(_ array: [[String: Any]]) -> [FavoritePlace] {
        array.compactMap { FavoritePlace(legacyDictionary: $0) }
    }

    public static func encodeLegacyArray(_ places: [FavoritePlace]) -> [[String: Any]] {
        places.map { $0.legacyDictionary }
    }
}
