//
//  AppGroupPaths.swift
//  Andromeda
//
//  Shared App Group container locations used by the app, the share extension
//  and the launchd daemon.
//

import Foundation

enum AppGroupPaths {
    static let suiteName = "group.live.cclerc.geraniumBookmarks"
    static let fallbackDaemonDirectory = "/var/mobile/Library/Andromeda"

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suiteName)
    }

    static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: suiteName)
    }

    /// File inside the App Group container, falling back to Documents.
    static func fileURL(named fileName: String) -> URL {
        if let groupURL = containerURL {
            return groupURL.appendingPathComponent(fileName)
        }
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return documents.appendingPathComponent(fileName)
    }

    static var daemonDirectory: String {
        if let groupURL = containerURL {
            return groupURL.path
        }
        return fallbackDaemonDirectory
    }
}
