//
//  SettingsStore.swift
//  Andromeda
//
//  Single source of truth for user settings in the UI layer.
//  Injected through the SwiftUI environment; background work should read
//  SettingsSnapshot instead.
//

import Combine
import Foundation

@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    @Published var tsBypass: Bool {
        didSet { defaults.set(tsBypass, forKey: SettingsKeys.tsBypass) }
    }
    @Published var updBypass: Bool {
        didSet { defaults.set(updBypass, forKey: SettingsKeys.updBypass) }
    }
    @Published var loggingAllowed: Bool {
        didSet { defaults.set(loggingAllowed, forKey: SettingsKeys.loggingAllowed) }
    }
    @Published var isFirstRun: Bool {
        didSet { defaults.set(isFirstRun, forKey: SettingsKeys.isFirstRun) }
    }
    @Published var minimSizeC: Double {
        didSet { defaults.set(minimSizeC, forKey: SettingsKeys.minimSizeC) }
    }
    @Published var keepCheckBoxesC: Bool {
        didSet { defaults.set(keepCheckBoxesC, forKey: SettingsKeys.keepCheckBoxesC) }
    }
    @Published var locSimAttemptNB: Int {
        didSet { defaults.set(locSimAttemptNB, forKey: SettingsKeys.locSimAttemptNB) }
    }
    @Published var locSimMultipleAttempts: Bool {
        didSet { defaults.set(locSimMultipleAttempts, forKey: SettingsKeys.locSimMultipleAttempts) }
    }
    @Published var usrUUID: String {
        didSet { defaults.set(usrUUID, forKey: SettingsKeys.usrUUID) }
    }
    @Published var languageCode: String {
        didSet { defaults.set(languageCode, forKey: SettingsKeys.languageCode) }
    }
    @Published var defaultTab: Int {
        didSet { defaults.set(defaultTab, forKey: SettingsKeys.defaultTab) }
    }
    @Published var firstCleanerTime: Bool {
        didSet { defaults.set(firstCleanerTime, forKey: SettingsKeys.firstCleanerTime) }
    }
    @Published var tmpClean: Bool {
        didSet { defaults.set(tmpClean, forKey: SettingsKeys.tmpClean) }
    }
    @Published var getSizes: Bool {
        didSet { defaults.set(getSizes, forKey: SettingsKeys.getSizes) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let snapshot = SettingsSnapshot.current(from: defaults)
        tsBypass = snapshot.tsBypass
        updBypass = snapshot.updBypass
        loggingAllowed = snapshot.loggingAllowed
        isFirstRun = snapshot.isFirstRun
        minimSizeC = snapshot.minimSizeC
        keepCheckBoxesC = snapshot.keepCheckBoxesC
        locSimAttemptNB = snapshot.locSimAttemptNB
        locSimMultipleAttempts = snapshot.locSimMultipleAttempts
        usrUUID = snapshot.usrUUID
        languageCode = snapshot.languageCode
        defaultTab = snapshot.defaultTab
        firstCleanerTime = snapshot.firstCleanerTime
        tmpClean = snapshot.tmpClean
        getSizes = snapshot.getSizes
    }
}
