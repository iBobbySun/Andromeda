//
//  Paths.swift
//  Andromeda
//
//  Developed by son3ra1n.
//

import Foundation
import SwiftUI
import AndromedaCore

/// Centralized filesystem paths for the Cleaner. Every consumer (cleanup,
/// size calculation, CustomPaths) reads paths and saved custom paths from here.
enum CleanerPaths {
    static let logmobileCachesPath = "/var/mobile/Library/Logs/"
    static let logCachesPath = "/var/log/"
    static let logsCachesPath = "/var/logs/"
    static let tmpCachesPath = "/var/tmp/"
    static let globalCachesPath = "/var/mobile/Library/Caches/com.apple.CacheDeleteAppContainerCaches.deathrow"
    static let mailmessdat = "/var/mobile/Library/Mail/MessageData"
    static let mailattach = "/var/mobile/Library/Mail/AttachmentData"
    static let deletedVideos = "/var/mobile/Media/PhotoData/Thumbnails/VideoKeyFrames/DCIM"
    static let deletedPhotos = "/var/mobile/Media/PhotoData/Thumbnails/V2/PhotoData/CPLAssets"
    static let phototmpCachePath = "/var/mobile/Media/PhotoData/CPL/storage/filecache/"
    static let photoOther = "/var/mobile/Media/PhotoData/Thumbnails/V2/DCIM"
    static let OTAPath = "/var/MobileSoftwareUpdate/MobileAsset/AssetsV2/com_apple_MobileAsset_SoftwareUpdate/"

    static let generalCachePaths: [String] = [
        logCachesPath,
        logmobileCachesPath,
        phototmpCachePath,
        logsCachesPath,
        globalCachesPath,
        mailmessdat,
        mailattach,
        deletedVideos,
        deletedPhotos,
        photoOther,
    ]
    static let otaCachePaths: [String] = [OTAPath]

    static let safariCachePaths: [String] = {
        let safariBundleDir = getBundleDir(bundleID: "com.apple.mobilesafari")
        return [
            removeFilePrefix("\(safariBundleDir)Library/Caches/"),
            removeFilePrefix("\(safariBundleDir)Library/Image Cache/"),
        ]
    }()

    static let leftoverCachePaths: [String] = [
        removeFilePrefix("\(getBundleDir(bundleID: "com.google.ios.youtube"))Documents/Carida_Files/"),
        removeFilePrefix("\(getBundleDir(bundleID: "com.zhiliaoapp.musically"))/Documents/drafts/"),
        removeFilePrefix("\(getBundleDir(bundleID: "com.atebits.Tweetie2"))/Caches/"),
        removeFilePrefix("\(getBundleDir(bundleID: "com.spotify.client"))/Caches/"),
    ]

    /// Builds a catalog that only scans container directories for selected categories.
    static func catalog(for selection: CleanerSelection) -> CleanerPathCatalog {
        CleanerPathCatalog(
            safariCachePaths: selection.safari ? safariCachePaths : [],
            generalCachePaths: generalCachePaths,
            temporaryDirectoryPath: tmpCachesPath,
            otaCachePaths: otaCachePaths,
            leftoverCachePaths: selection.leftoverCaches ? leftoverCachePaths : []
        )
    }

    /// Full catalog covering all categories.
    static var catalog: CleanerPathCatalog {
        CleanerPathCatalog(
            safariCachePaths: safariCachePaths,
            generalCachePaths: generalCachePaths,
            temporaryDirectoryPath: tmpCachesPath,
            otaCachePaths: otaCachePaths,
            leftoverCachePaths: leftoverCachePaths
        )
    }
}

/// UserDefaults-backed storage for the custom paths list (the "savedPaths"
/// key and its [String] format stay frozen).
enum CustomPathsStore {
    static let defaultsKey = "savedPaths"

    static func load(from defaults: UserDefaults = .standard) -> [String] {
        defaults.stringArray(forKey: defaultsKey) ?? []
    }

    static func save(_ paths: [String], to defaults: UserDefaults = .standard) {
        defaults.set(paths, forKey: defaultsKey)
    }
}

// credit to bomberfish
func getBundleDir(bundleID: String) -> URL {
    let fm = FileManager.default
    var returnedURL: URL?
    var dirlist = [""]

    do {
        dirlist = try fm.contentsOfDirectory(atPath: "/var/mobile/Containers/Data/Application/")
    } catch {
        return URL(fileURLWithPath: "Could not access/var/mobile/Containers/Data/Application/.\n\(error.localizedDescription)")
    }

    for dir in dirlist {
        let mmpath = "/var/mobile/Containers/Data/Application/" + dir + "/.com.apple.mobile_container_manager.metadata.plist"
        do {
            if fm.fileExists(atPath: mmpath) {
                let plist = try PropertyListSerialization.propertyList(
                    from: Data(contentsOf: URL(fileURLWithPath: mmpath)),
                    options: [],
                    format: nil
                )
                let mmDict = plist as? [String: Any] ?? [:]
                if (mmDict["MCMMetadataIdentifier"] as? String) == bundleID {
                    returnedURL = URL(fileURLWithPath: "/var/mobile/Containers/Data/Application/").appendingPathComponent(dir)
                }
            } else {
                print("WARNING: Directory \(dir) does not have a metadata plist")
            }
        } catch {
            print("Could not get data of \(mmpath): \(error.localizedDescription)")
            return URL(fileURLWithPath: "Could not get data of \(mmpath): \(error.localizedDescription)")
        }
    }
    if let returnedURL = returnedURL {
        return returnedURL
    } else {
        return URL(fileURLWithPath: "App \(bundleID) cannot be found, is a system app, or is not installed.")
    }
}

// catgpt
func removeFilePrefix(_ urlString: String) -> String {
    if urlString.hasPrefix("file://") {
        let index = urlString.index(urlString.startIndex, offsetBy: 7)
        return String(urlString[index...])
    }
    return urlString
}

func calculateDirectorySizeAsync(url: URL, completion: @escaping (Double) -> Void) {
    DispatchQueue.global().async {
        let size = Double(directorySize(at: url))
        DispatchQueue.main.async {
            completion(size)
        }
    }
}

func getSizeForGeneralCaches(completion: @escaping (Double) -> Void) {
    var globalCacheSize: Double = 0
    let paths = CleanerPaths.generalCachePaths + [CleanerPaths.tmpCachesPath]

    var remainingPaths = paths.count
    guard remainingPaths > 0 else {
        completion(0)
        return
    }

    for path in paths {
        calculateDirectorySizeAsync(url: URL(fileURLWithPath: path)) { size in
            globalCacheSize += size
            remainingPaths -= 1

            if remainingPaths == 0 {
                completion(globalCacheSize)
            }
        }
    }
}

func getSizeForSafariCaches(completion: @escaping (Double) -> Void) {
    let paths = CleanerPaths.safariCachePaths
    guard paths.count >= 2 else {
        completion(0)
        return
    }
    var safariCacheSize: Double = 0
    calculateDirectorySizeAsync(url: URL(fileURLWithPath: paths[0])) { size in
        safariCacheSize += size
        calculateDirectorySizeAsync(url: URL(fileURLWithPath: paths[1])) { size in
            safariCacheSize += size
            completion(safariCacheSize)
        }
    }
}

func getSizeForOTA(completion: @escaping (Double) -> Void) {
    guard let path = CleanerPaths.otaCachePaths.first else {
        completion(0)
        return
    }
    calculateDirectorySizeAsync(url: URL(fileURLWithPath: path)) { size in
        completion(size)
    }
}

func getSizeForAppLeftover(completion: @escaping (Double) -> Void) {
    var leftOverCacheSize: Double = 0
    let paths = CleanerPaths.leftoverCachePaths
    var remainingPaths = paths.count
    guard remainingPaths > 0 else {
        completion(0)
        return
    }

    for path in paths {
        calculateDirectorySizeAsync(url: URL(fileURLWithPath: path)) { size in
            leftOverCacheSize += size
            remainingPaths -= 1

            if remainingPaths == 0 {
                completion(leftOverCacheSize)
            }
        }
    }
}

func getSizeForCustom(completion: @escaping (Double) -> Void) {
    var customPathSize: Double = 0
    let paths = CustomPathsStore.load()
    var remainingPaths = paths.count
    guard remainingPaths > 0 else {
        completion(0)
        return
    }

    for path in paths {
        calculateDirectorySizeAsync(url: URL(fileURLWithPath: path)) { size in
            customPathSize += size
            remainingPaths -= 1

            if remainingPaths == 0 {
                completion(customPathSize)
            }
        }
    }
}

func draftWarning(isEnabled: Bool = false)-> String {
    if isEnabled {
        return "\nThe options you selected will clean your Drafts in some apps (e.g. TikTok)"
    }
    else {
        return ""
    }
}

func customTest(isEnabled: Bool = false)-> String {
    let paths = CustomPathsStore.load()
    if !paths.isEmpty{
        return "\nCustom Paths: Enabled"
    }
    else {
        return ""
    }
}
