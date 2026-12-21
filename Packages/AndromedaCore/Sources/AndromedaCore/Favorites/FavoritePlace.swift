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

    /// Maps each valid decoded element index back to its original slot in `array`.
    public static func validRawIndices(in array: [[String: Any]]) -> [Int] {
        array.indices.filter { FavoritePlace(legacyDictionary: array[$0]) != nil }
    }

    /// Updates the entry corresponding to a filtered (valid-only) index while
    /// leaving malformed entries untouched at their original slots.
    public static func updatingLegacyArray(
        _ array: [[String: Any]],
        atValidIndex index: Int,
        with place: FavoritePlace
    ) -> [[String: Any]]? {
        let validIndices = validRawIndices(in: array)
        guard index >= 0, index < validIndices.count else { return nil }
        var copy = array
        copy[validIndices[index]] = place.legacyDictionary
        return copy
    }

    /// Deletes the entry corresponding to a filtered (valid-only) index while
    /// leaving malformed entries untouched.
    public static func deletingFromLegacyArray(
        _ array: [[String: Any]],
        atValidIndex index: Int
    ) -> [[String: Any]]? {
        let validIndices = validRawIndices(in: array)
        guard index >= 0, index < validIndices.count else { return nil }
        var copy = array
        copy.remove(at: validIndices[index])
        return copy
    }

    /// Reorders entries using filtered (valid-only) offsets, writing the
    /// reordered valid entries back into their existing slots so malformed
    /// entries remain untouched at their original indices.
    public static func movingInLegacyArray(
        _ array: [[String: Any]],
        fromValidOffsets source: IndexSet,
        toValidOffset destination: Int
    ) -> [[String: Any]]? {
        let validIndices = validRawIndices(in: array)
        guard !source.isEmpty,
              source.allSatisfy({ $0 >= 0 && $0 < validIndices.count }),
              destination >= 0, destination <= validIndices.count else {
            return nil
        }

        var validItems = validIndices.map { array[$0] }
        let moving = source.sorted().map { validItems[$0] }
        let removedBeforeDest = source.filter { $0 < destination }.count
        for index in source.sorted(by: >) {
            validItems.remove(at: index)
        }
        let insertIndex = max(0, min(validItems.count, destination - removedBeforeDest))
        validItems.insert(contentsOf: moving, at: insertIndex)

        var copy = array
        for (slot, item) in zip(validIndices, validItems) {
            copy[slot] = item
        }
        return copy
    }
}
