//
//  DaemonClient.swift
//  Andromeda
//
//  Typed client for the privileged GeraniumRootHelper binary. Replaces the
//  previous stringly-typed RootHelper wrappers and logs non-zero exits.
//

import Foundation
import os

/// Commands understood by GeraniumRootHelper's argv[1] dispatcher.
enum DaemonCommand {
    case writeData(String, URL)
    case move(from: URL, to: URL)
    case copy(from: URL, to: URL)
    case createDirectory(URL)
    case removeItem(URL)
    case setPermission(URL)
    case setDaemonPermission(URL)
    case rebuildIconCache
    case loadMCM
    case installDaemon(helperPath: String, plistPath: String, label: String)
    case uninstallDaemon(label: String)
    case installScheduleFile(source: String, destination: String)
    case seedTask(id: String, timestamp: String)
    case setLocation(latitude: Double, longitude: Double, altitude: Double)

    /// Human-readable command name used for logging.
    var name: String {
        switch self {
        case .writeData: return "writedata"
        case .move: return "filemove"
        case .copy: return "filecopy"
        case .createDirectory: return "makedirectory"
        case .removeItem: return "removeitem"
        case .setPermission: return "permissionset"
        case .setDaemonPermission: return "daemonperm"
        case .rebuildIconCache: return "rebuildiconcache"
        case .loadMCM: return "loadMCM"
        case .installDaemon: return "installdaemon"
        case .uninstallDaemon: return "uninstalldaemon"
        case .installScheduleFile: return "installschedules"
        case .seedTask: return "seedtask"
        case .setLocation: return "setlocation"
        }
    }

    /// Exact argv passed to GeraniumRootHelper (argv[0] is the tool path).
    var arguments: [String] {
        switch self {
        case .writeData(let str, let url):
            return ["writedata", str, url.path]
        case .move(let from, let to):
            return ["filemove", from.path, to.path]
        case .copy(let from, let to):
            return ["filecopy", from.path, to.path]
        case .createDirectory(let url):
            return ["makedirectory", url.path, ""]
        case .removeItem(let url):
            return ["removeitem", url.path, ""]
        case .setPermission(let url):
            return ["permissionset", url.path, ""]
        case .setDaemonPermission(let url):
            return ["daemonperm", url.path, ""]
        case .rebuildIconCache:
            return ["rebuildiconcache", "", ""]
        case .loadMCM:
            return ["", "", ""]
        case .installDaemon(let helperPath, let plistPath, let label):
            return ["installdaemon", helperPath, plistPath, label]
        case .uninstallDaemon(let label):
            return ["uninstalldaemon", label]
        case .installScheduleFile(let source, let destination):
            return ["installschedules", source, destination]
        case .seedTask(let id, let timestamp):
            return ["seedtask", id, timestamp]
        case .setLocation(let latitude, let longitude, let altitude):
            return [
                "setlocation",
                String(format: "%.6f", latitude),
                String(format: "%.6f", longitude),
                String(format: "%.1f", altitude),
            ]
        }
    }
}

struct DaemonCommandResult: Equatable, CustomStringConvertible {
    let command: String
    let exitCode: Int32

    var succeeded: Bool { exitCode == 0 }

    var description: String {
        "\(command) exited with code \(exitCode)"
    }
}

final class DaemonClient {
    static let shared = DaemonClient()

    private let helperURLProvider: () -> URL?
    private let logger = Logger(subsystem: "com.son3ra1n.andromeda", category: "DaemonClient")

    init(helperURLProvider: @escaping () -> URL? = {
        Bundle.main.url(forAuxiliaryExecutable: "GeraniumRootHelper")
    }) {
        self.helperURLProvider = helperURLProvider
    }

    var helperPath: String {
        helperURLProvider()?.path ?? "/"
    }

    /// Runs a helper command and records non-zero exit codes.
    @discardableResult
    func run(_ command: DaemonCommand) -> DaemonCommandResult {
        let arguments = command.arguments
        let exitCode = Int32(spawnRoot(helperPath, arguments, nil, nil))
        let result = DaemonCommandResult(command: command.name, exitCode: exitCode)
        if !result.succeeded {
            logger.error("\(result.description, privacy: .public)")
        }
        return result
    }

    // MARK: - File operations

    @discardableResult
    func writeStr(_ str: String, to url: URL) -> DaemonCommandResult {
        run(.writeData(str, url))
    }

    @discardableResult
    func move(from sourceURL: URL, to destURL: URL) -> DaemonCommandResult {
        run(.move(from: sourceURL, to: destURL))
    }

    @discardableResult
    func copy(from sourceURL: URL, to destURL: URL) -> DaemonCommandResult {
        run(.copy(from: sourceURL, to: destURL))
    }

    @discardableResult
    func createDirectory(at url: URL) -> DaemonCommandResult {
        run(.createDirectory(url))
    }

    @discardableResult
    func removeItem(at url: URL) -> DaemonCommandResult {
        run(.removeItem(url))
    }

    @discardableResult
    func setPermission(url: URL) -> DaemonCommandResult {
        run(.setPermission(url))
    }

    @discardableResult
    func setDaemonPermission(url: URL) -> DaemonCommandResult {
        run(.setDaemonPermission(url))
    }

    @discardableResult
    func rebuildIconCache() -> DaemonCommandResult {
        run(.rebuildIconCache)
    }

    @discardableResult
    func loadMCM() -> DaemonCommandResult {
        run(.loadMCM)
    }

    // MARK: - Scheduled-location LaunchDaemon

    @discardableResult
    func installScheduleDaemon(helperPath: String, plistPath: String, label: String) -> DaemonCommandResult {
        run(.installDaemon(helperPath: helperPath, plistPath: plistPath, label: label))
    }

    @discardableResult
    func uninstallScheduleDaemon(label: String) -> DaemonCommandResult {
        run(.uninstallDaemon(label: label))
    }

    @discardableResult
    func installScheduleFile(source: String, destination: String) -> DaemonCommandResult {
        run(.installScheduleFile(source: source, destination: destination))
    }

    @discardableResult
    func seedScheduledTask(id: String, timestamp: String) -> DaemonCommandResult {
        run(.seedTask(id: id, timestamp: timestamp))
    }

    @discardableResult
    func setSimulatedLocationFromDaemon(latitude: Double, longitude: Double, altitude: Double) -> DaemonCommandResult {
        run(.setLocation(latitude: latitude, longitude: longitude, altitude: altitude))
    }
}
