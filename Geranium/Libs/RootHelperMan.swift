//
//  RootHelperMan.swift
//  Andromeda
//
//  Developed by son3ra1n.
//

// thanks sourceloc
import UIKit

class RootHelper {
    static let rootHelperPath = Bundle.main.url(forAuxiliaryExecutable: "GeraniumRootHelper")?.path ?? "/"
    
    static func whatsthePath() -> String {
        return rootHelperPath
    }
    
    static func writeStr(_ str: String, to url: URL) -> String  {
        let code = spawnRoot(rootHelperPath, ["writedata", str, url.path], nil, nil)
        return String(code)
    }
    static func move(from sourceURL: URL, to destURL: URL) -> String {
        let code = spawnRoot(rootHelperPath, ["filemove", sourceURL.path, destURL.path], nil, nil)
        return String(code)
    }
    static func copy(from sourceURL: URL, to destURL: URL) -> String {
        let code = spawnRoot(rootHelperPath, ["filecopy", sourceURL.path, destURL.path], nil, nil)
        return String(code)
    }
    static func createDirectory(at url: URL) -> String {
        let code = spawnRoot(rootHelperPath,  ["makedirectory", url.path, ""], nil, nil)
        return String(code)
    }
    static func removeItem(at url: URL) -> String  {
        let code = spawnRoot(rootHelperPath, ["removeitem", url.path, ""], nil, nil)
        return String(code)
    }
    static func setPermission(url: URL) -> String {
        let code = spawnRoot(rootHelperPath, ["permissionset", url.path, ""], nil, nil)
        return String(code)
    }
    static func setDaemonPermission(url: URL) -> String {
        let code = spawnRoot(rootHelperPath, ["daemonperm", url.path, ""], nil, nil)
        return String(code)
    }
    static func rebuildIconCache() -> String {
        let code = spawnRoot(rootHelperPath, ["rebuildiconcache", "", ""], nil, nil)
        return String(code)
    }
    static func loadMCM() -> String {
        let code = spawnRoot(rootHelperPath, ["", "", ""], nil, nil)
        return String(code)
    }

    // MARK: - Scheduled-location LaunchDaemon

    static func installScheduleDaemon(helperPath: String, plistPath: String, label: String) -> Int {
        return Int(spawnRoot(rootHelperPath, ["installdaemon", helperPath, plistPath, label], nil, nil))
    }

    static func uninstallScheduleDaemon(label: String) -> Int {
        return Int(spawnRoot(rootHelperPath, ["uninstalldaemon", label], nil, nil))
    }

    static func installScheduleFile(source: String, destination: String) -> Int {
        return Int(spawnRoot(rootHelperPath, ["installschedules", source, destination], nil, nil))
    }

    static func seedScheduledTask(id: String, timestamp: String) -> Int {
        return Int(spawnRoot(rootHelperPath, ["seedtask", id, timestamp], nil, nil))
    }

    static func setSimulatedLocationFromDaemon(latitude: Double, longitude: Double, altitude: Double) -> Int {
        let lat = String(format: "%.6f", latitude)
        let lon = String(format: "%.6f", longitude)
        let alt = String(format: "%.1f", altitude)
        return Int(spawnRoot(rootHelperPath, ["setlocation", lat, lon, alt], nil, nil))
    }
}
