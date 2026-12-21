//
//  FavoriteStore.swift
//  Andromeda
//
//  Persists favorite places in the App Group UserDefaults "bookmarks" key.
//
//  IMPORTANT: the on-disk format is frozen as an array of
//  ["name": String, "lat": Double, "long": Double] dictionaries. The
//  Bookmark Location share extension reads and writes this key directly with
//  [[String: Any]]; storing Codable JSON or a wrapped object here would make
//  the extension read an empty list and overwrite all existing bookmarks.
//

import Foundation
import AndromedaCore

final class FavoriteStore {
    static let shared = FavoriteStore()
    static let bookmarksKey = "bookmarks"

    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = AppGroupPaths.sharedDefaults) {
        self.defaults = defaults
    }

    func load() -> [FavoritePlace] {
        let raw = rawDictionaries()
        let places = FavoritePlace.decodeLegacyArray(raw)
        if places.count != raw.count {
            StorageLog.logger.error("Skipped \(raw.count - places.count, privacy: .public) malformed bookmark entries")
        }
        return places
    }

    @discardableResult
    func add(_ place: FavoritePlace) -> Bool {
        var raw = rawDictionaries()
        raw.append(place.legacyDictionary)
        return write(raw)
    }

    @discardableResult
    func update(at index: Int, with place: FavoritePlace) -> Bool {
        let raw = rawDictionaries()
        guard let updated = FavoritePlace.updatingLegacyArray(raw, atValidIndex: index, with: place) else {
            return false
        }
        return write(updated)
    }

    @discardableResult
    func delete(at index: Int) -> Bool {
        let raw = rawDictionaries()
        guard let updated = FavoritePlace.deletingFromLegacyArray(raw, atValidIndex: index) else {
            return false
        }
        return write(updated)
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let raw = rawDictionaries()
        guard let updated = FavoritePlace.movingInLegacyArray(
            raw,
            fromValidOffsets: source,
            toValidOffset: destination
        ) else {
            return
        }
        write(updated)
    }

    @discardableResult
    func replaceAll(_ places: [FavoritePlace]) -> Bool {
        write(FavoritePlace.encodeLegacyArray(places))
    }

    private func rawDictionaries() -> [[String: Any]] {
        guard let array = defaults?.array(forKey: Self.bookmarksKey) else { return [] }
        let dictionaries = array.compactMap { $0 as? [String: Any] }
        if dictionaries.count != array.count {
            StorageLog.logger.error("Skipped \(array.count - dictionaries.count, privacy: .public) non-dictionary bookmark entries")
        }
        return dictionaries
    }

    @discardableResult
    private func write(_ raw: [[String: Any]]) -> Bool {
        guard let defaults else {
            StorageLog.logger.error("App Group UserDefaults suite is unavailable; bookmark change was not saved")
            return false
        }
        defaults.set(raw, forKey: Self.bookmarksKey)
        return true
    }
}
