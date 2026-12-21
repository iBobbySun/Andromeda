//
//  PlistService.swift
//  Andromeda
//
//  Shared plist read/write helpers and the launchd / supervision plist
//  operations used by DaemonMan, ByeTime and Supervise.
//

import Foundation
import AndromedaCore

enum PlistServiceError: LocalizedError, Equatable {
    case unreadable(path: String)
    case invalidFormat(path: String)
    case encodingFailed
    case writeFailed(path: String)
    case helperFailed(command: String, exitCode: Int32)

    var errorDescription: String? {
        switch self {
        case .unreadable(let path):
            return "Could not read plist at \(path)"
        case .invalidFormat(let path):
            return "Invalid plist format at \(path)"
        case .encodingFailed:
            return "Could not encode plist"
        case .writeFailed(let path):
            return "Could not write plist at \(path)"
        case .helperFailed(let command, let exitCode):
            return "\(command) failed with code \(exitCode)"
        }
    }
}

final class PlistService {
    static let shared = PlistService()

    static let disabledPlistPath = "/var/db/com.apple.xpc.launchd/disabled.plist"
    static let workingPlistPath = "/var/mobile/Documents/disabled.plist"
    static let disabledBackupPath = "/var/mobile/Documents/disabled.gerackup"
    static let migratedPlistPath = "/var/db/com.apple.xpc.launchd/disabled.migrated"
    static let launchDaemonsDirectory = "/System/Library/LaunchDaemons"
    static let supervisionPlistPath = "/var/containers/Shared/SystemGroup/systemgroup.com.apple.configurationprofiles/Library/ConfigurationProfiles/CloudConfigurationDetails.plist"

    private let client: DaemonClient
    private let fileManager: FileManager

    init(client: DaemonClient = .shared, fileManager: FileManager = .default) {
        self.client = client
        self.fileManager = fileManager
    }

    // MARK: - Generic plist read/write

    func readDictionary(atPath path: String) throws -> [String: Any] {
        guard let data = fileManager.contents(atPath: path) else {
            throw PlistServiceError.unreadable(path: path)
        }
        do {
            return try PlistCoding.decodeDictionary(from: data)
        } catch {
            throw PlistServiceError.invalidFormat(path: path)
        }
    }

    func writeDictionary(_ dictionary: [String: Any], toPath path: String) throws {
        let data: Data
        do {
            data = try PlistCoding.encodeXML(dictionary)
        } catch {
            throw PlistServiceError.encodingFailed
        }
        do {
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
        } catch {
            throw PlistServiceError.writeFailed(path: path)
        }
    }

    // MARK: - launchd disabled.plist

    private func check(_ result: DaemonCommandResult) throws {
        guard result.succeeded else {
            throw PlistServiceError.helperFailed(command: result.command, exitCode: result.exitCode)
        }
    }

    /// Copies disabled.plist to the working copy, applies `mutate`, and
    /// installs the result back with 0644 permissions.
    private func updateDisabledPlist(_ mutate: (inout [String: Any]) -> Void) throws {
        let workingURL = URL(fileURLWithPath: Self.workingPlistPath)
        let targetURL = URL(fileURLWithPath: Self.disabledPlistPath)

        _ = client.removeItem(at: workingURL)
        try check(client.copy(from: targetURL, to: workingURL))
        try check(client.setPermission(url: workingURL))

        var dictionary: [String: Any]
        do {
            dictionary = try readDictionary(atPath: Self.workingPlistPath)
        } catch {
            _ = client.removeItem(at: workingURL)
            throw error
        }

        mutate(&dictionary)

        do {
            try writeDictionary(dictionary, toPath: Self.workingPlistPath)
        } catch {
            _ = client.removeItem(at: workingURL)
            throw error
        }

        try check(client.removeItem(at: targetURL))
        try check(client.move(from: workingURL, to: targetURL))
        try check(client.setDaemonPermission(url: targetURL))
        _ = client.removeItem(at: workingURL)
    }

    /// Sets one daemon label in launchd's disabled.plist.
    func setDaemonDisabled(_ label: String, disabled: Bool = true) throws {
        try setDaemonsDisabled([label], disabled: disabled)
    }

    /// Updates several daemon labels with a single read-modify-write pass.
    func setDaemonsDisabled(_ labels: [String], disabled: Bool = true) throws {
        guard !labels.isEmpty else { return }
        try updateDisabledPlist { dictionary in
            var updated = dictionary
            for label in labels {
                updated = DisabledDaemons.setting(label, disabled: disabled, in: updated)
            }
            dictionary = updated
        }
    }

    /// Removes labels from launchd's disabled.plist (re-enabling daemons).
    func removeDisabledDaemons(_ labels: [String]) throws {
        guard !labels.isEmpty else { return }
        try updateDisabledPlist { dictionary in
            dictionary = DisabledDaemons.removing(labels: labels, from: dictionary)
        }
    }

    // MARK: - Disabled daemons manager

    /// Copies the system disabled.plist to the working copy for editing.
    func prepareDisabledPlistForEditing() throws {
        let workingURL = URL(fileURLWithPath: Self.workingPlistPath)
        let sourceURL = URL(fileURLWithPath: Self.disabledPlistPath)
        _ = client.removeItem(at: workingURL)
        try check(client.copy(from: sourceURL, to: workingURL))
        try check(client.setPermission(url: workingURL))
    }

    /// Loads the disabled-daemon flags from the working copy.
    func readWorkingDisabledDaemons() throws -> [String: Bool] {
        let dictionary = try readDictionary(atPath: Self.workingPlistPath)
        var daemons: [String: Bool] = [:]
        for (key, value) in dictionary {
            if let boolValue = value as? Bool {
                daemons[key] = boolValue
            } else if let number = value as? NSNumber {
                daemons[key] = number.boolValue
            }
        }
        return daemons
    }

    /// Writes the edited working copy and installs it as disabled.plist.
    /// Preserves non-Bool entries (such as legacy array keys) from the working
    /// copy so editing Bool flags never strips unrelated launchd metadata.
    func saveWorkingDisabledDaemons(_ daemons: [String: Bool]) throws {
        var merged = (try? readDictionary(atPath: Self.workingPlistPath)) ?? [:]
        for (key, value) in merged where value is Bool || value is NSNumber {
            merged.removeValue(forKey: key)
        }
        for (key, value) in daemons {
            merged[key] = value
        }
        try writeDictionary(merged, toPath: Self.workingPlistPath)
        let workingURL = URL(fileURLWithPath: Self.workingPlistPath)
        let targetURL = URL(fileURLWithPath: Self.disabledPlistPath)
        try check(client.removeItem(at: targetURL))
        try check(client.move(from: workingURL, to: targetURL))
        try check(client.setDaemonPermission(url: targetURL))
    }

    /// Backs up disabled.plist to disabled.gerackup and removes launchd's copies.
    /// Stages the new backup before replacing any existing backup so a missing
    /// disabled.plist never wipes the previous backup.
    func resetDisabledDaemons() throws {
        let workingURL = URL(fileURLWithPath: Self.workingPlistPath)
        let targetURL = URL(fileURLWithPath: Self.disabledPlistPath)
        let backupURL = URL(fileURLWithPath: Self.disabledBackupPath)
        let stagedBackupURL = URL(fileURLWithPath: Self.disabledBackupPath + ".tmp")
        let migratedURL = URL(fileURLWithPath: Self.migratedPlistPath)
        _ = client.removeItem(at: workingURL)
        _ = client.removeItem(at: stagedBackupURL)
        try check(client.copy(from: targetURL, to: stagedBackupURL))
        _ = client.removeItem(at: backupURL)
        try check(client.move(from: stagedBackupURL, to: backupURL))
        try check(client.removeItem(at: targetURL))
        _ = client.removeItem(at: migratedURL)
    }

    /// Removes the temporary working copy used by the manager.
    func discardWorkingDisabledPlist() {
        _ = client.removeItem(at: URL(fileURLWithPath: Self.workingPlistPath))
    }

    // MARK: - Supervise (CloudConfigurationDetails.plist)

    func writeSupervisionPlist(organizationName: String?, supervised: Bool) throws {
        let dictionary = SupervisionConfiguration.makePlistDictionary(organizationName: organizationName, supervised: supervised)
        try writeDictionary(dictionary, toPath: Self.supervisionPlistPath)
    }

    // MARK: - LaunchDaemons metadata

    func readDaemonLabel(forFileNamed fileName: String) throws -> String? {
        let path = "\(Self.launchDaemonsDirectory)/\(fileName).plist"
        let dictionary = try readDictionary(atPath: path)
        return dictionary["Label"] as? String
    }
}
