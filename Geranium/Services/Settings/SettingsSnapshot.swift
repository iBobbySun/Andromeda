//
//  SettingsSnapshot.swift
//  Andromeda
//
//  Immutable, thread-safe snapshot of user settings for background services.
//  UI code should use SettingsStore via @EnvironmentObject instead.
//

import Foundation
import UIKit

enum SettingsKeys {
    static let tsBypass = "TSBypass"
    static let updBypass = "UPDBypass"
    static let loggingAllowed = "isLoggingAllowed"
    static let isFirstRun = "isFirstRun"
    static let minimSizeC = "minimSizeC"
    static let keepCheckBoxesC = "keepCheckBoxesC"
    static let locSimAttemptNB = "LocSimAttempts"
    static let locSimMultipleAttempts = "locSimMultipleAttempts"
    static let usrUUID = "usrUUID"
    static let languageCode = "languageCode"
    static let defaultTab = "defaultTab"
    static let firstCleanerTime = "firstCleanerTime"
    static let tmpClean = "tmpClean"
    static let getSizes = "getSizes"
}

struct SettingsSnapshot: Equatable {
    let tsBypass: Bool
    let updBypass: Bool
    let loggingAllowed: Bool
    let isFirstRun: Bool
    let minimSizeC: Double
    let keepCheckBoxesC: Bool
    let locSimAttemptNB: Int
    let locSimMultipleAttempts: Bool
    let usrUUID: String
    let languageCode: String
    let defaultTab: Int
    let firstCleanerTime: Bool
    let tmpClean: Bool
    let getSizes: Bool

    /// Reads the current settings from `defaults`. Safe to call from any queue.
    static func current(from defaults: UserDefaults = .standard) -> SettingsSnapshot {
        func boolValue(_ key: String, default defaultValue: Bool) -> Bool {
            guard defaults.object(forKey: key) != nil else { return defaultValue }
            return defaults.bool(forKey: key)
        }
        func intValue(_ key: String, default defaultValue: Int) -> Int {
            guard defaults.object(forKey: key) != nil else { return defaultValue }
            return defaults.integer(forKey: key)
        }
        func doubleValue(_ key: String, default defaultValue: Double) -> Double {
            guard defaults.object(forKey: key) != nil else { return defaultValue }
            return defaults.double(forKey: key)
        }
        func stringValue(_ key: String, default defaultValue: String) -> String {
            defaults.string(forKey: key) ?? defaultValue
        }

        let usrUUID: String
        if let stored = defaults.string(forKey: SettingsKeys.usrUUID) {
            usrUUID = stored
        } else if Thread.isMainThread {
            usrUUID = UIDevice.current.identifierForVendor?.uuidString ?? "unknown"
        } else {
            usrUUID = "unknown"
        }
        return SettingsSnapshot(
            tsBypass: boolValue(SettingsKeys.tsBypass, default: false),
            updBypass: boolValue(SettingsKeys.updBypass, default: false),
            loggingAllowed: boolValue(SettingsKeys.loggingAllowed, default: true),
            isFirstRun: boolValue(SettingsKeys.isFirstRun, default: true),
            minimSizeC: doubleValue(SettingsKeys.minimSizeC, default: 50.0),
            keepCheckBoxesC: boolValue(SettingsKeys.keepCheckBoxesC, default: true),
            locSimAttemptNB: intValue(SettingsKeys.locSimAttemptNB, default: 1),
            locSimMultipleAttempts: boolValue(SettingsKeys.locSimMultipleAttempts, default: false),
            usrUUID: usrUUID,
            languageCode: stringValue(SettingsKeys.languageCode, default: ""),
            defaultTab: intValue(SettingsKeys.defaultTab, default: 1),
            firstCleanerTime: boolValue(SettingsKeys.firstCleanerTime, default: true),
            tmpClean: boolValue(SettingsKeys.tmpClean, default: true),
            getSizes: boolValue(SettingsKeys.getSizes, default: false)
        )
    }
}
