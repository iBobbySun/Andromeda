//
//  FileCleaner.swift
//  Andromeda
//
//  Developed by son3ra1n.
//

import Foundation
import AndromedaCore

/// RootHelper-backed directory remover for the Cleaner.
struct DaemonCleanerFileRemover: CleanerFileRemoving {
    func removeContents(ofPath path: String) -> Bool {
        guard CleanerPathCollector.isSafePath(path) else {
            StorageLog.logger.error("Skipped unsafe cleaner path: \(path, privacy: .public)")
            return true
        }
        let client = DaemonClient.shared
        let url = URL(fileURLWithPath: path)
        client.setPermission(url: url)
        let removeResult = client.removeItem(at: url)
        client.createDirectory(at: url)
        // Set permissions again, otherwise mobile-registered paths stop working.
        client.setPermission(url: url)
        return removeResult.exitCode == 0
    }
}

enum CleanerService {
    /// Collects the deletion plan for the selected categories and executes it
    /// on a background queue. Settings (safe-clean / tmp directory), custom
    /// paths, path catalog and remover are all injected by the caller.
    static func clean(
        selection: CleanerSelection,
        lowSize: Bool,
        includeTemporaryDirectory: Bool,
        customPaths: [String]? = nil,
        catalog: CleanerPathCatalog? = nil,
        remover: CleanerFileRemoving = DaemonCleanerFileRemover(),
        progressHandler: @escaping (Double) -> Void
    ) {
        DispatchQueue.global().async {
            if lowSize {
                usleep(500000)
            }
            let resolvedCatalog = catalog ?? CleanerPaths.catalog(for: selection)
            let resolvedCustomPaths = customPaths ?? CustomPathsStore.load()
            let plan = CleanerPathCollector.collectPlan(
                selection: selection,
                includeTemporaryDirectory: includeTemporaryDirectory,
                catalog: resolvedCatalog,
                customPaths: resolvedCustomPaths
            )
            _ = CleanerDeletionService().run(plan: plan, remover: remover) { step in
                DispatchQueue.main.async {
                    progressHandler(step)
                    miniimpactVibrate()
                }
            }
        }
    }
}

// Adapted from https://stackoverflow.com/a/59425817
func directorySize(at url: URL) -> Int64 {
    let fileManager = FileManager.default
    var isDirectory: ObjCBool = false
    guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
        return 22
    }

    if !isDirectory.boolValue {
        return 26
    }

    var totalSize: Int64 = 0

    do {
        let contents = try fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        for item in contents {
            var isDir: ObjCBool = false
            guard fileManager.fileExists(atPath: item.path, isDirectory: &isDir) else {
                continue
            }

            if isDir.boolValue {
                DaemonClient.shared.setPermission(url: item)
                totalSize += directorySize(at: item)
            } else {
                DaemonClient.shared.setPermission(url: item)

                if let fileSize = (try? fileManager.attributesOfItem(atPath: item.path)[.size]) as? Int64 {
                    totalSize += fileSize
                }
            }
        }
    } catch {
        print("Error calculating folder size: \(error.localizedDescription)")
    }

    return totalSize
}
