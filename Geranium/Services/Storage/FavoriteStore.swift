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
        var raw = rawDictionaries()
        guard index >= 0, index < raw.count else { return false }
        raw[index] = place.legacyDictionary
        return write(raw)
    }

    @discardableResult
    func delete(at index: Int) -> Bool {
        var raw = rawDictionaries()
        guard index >= 0, index < raw.count else { return false }
        raw.remove(at: index)
        return write(raw)
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var raw = rawDictionaries()
        raw.move(fromOffsets: source, toOffset: destination)
        write(raw)
    }

    @discardableResult
    func replaceAll(_ places: [FavoritePlace]) -> Bool {
        write(FavoritePlace.encodeLegacyArray(places))
    }

    private func rawDictionaries() -> [[String: Any]] {
        defaults?.array(forKey: Self.bookmarksKey) as? [[String: Any]] ?? []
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
