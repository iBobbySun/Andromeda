//
//  CleanerPathCollector.swift
//  AndromedaCore
//
//  Pure path collection for the Cleaner feature. The app resolves the actual
//  filesystem locations (App Group containers, bundle directories, saved
//  custom paths) and injects them as a CleanerPathCatalog.
//

import Foundation

/// Cache categories selected by the user in the Cleaner UI.
public struct CleanerSelection: Equatable {
    public var safari: Bool
    public var appCaches: Bool
    public var otaCaches: Bool
    public var leftoverCaches: Bool
    public var customPaths: Bool

    public init(
        safari: Bool = false,
        appCaches: Bool = false,
        otaCaches: Bool = false,
        leftoverCaches: Bool = false,
        customPaths: Bool = false
    ) {
        self.safari = safari
        self.appCaches = appCaches
        self.otaCaches = otaCaches
        self.leftoverCaches = leftoverCaches
        self.customPaths = customPaths
    }

    public var isEmpty: Bool {
        !safari && !appCaches && !otaCaches && !leftoverCaches && !customPaths
    }
}

public enum CleanerCategory: String, Equatable, CaseIterable {
    case safari
    case generalCaches
    case otaCaches
    case customPaths
    case leftoverCaches
}

/// Resolved filesystem locations used by the Cleaner. Injected from the app so
/// the collector stays pure and testable.
public struct CleanerPathCatalog: Equatable {
    public let safariCachePaths: [String]
    public let generalCachePaths: [String]
    public let temporaryDirectoryPath: String
    public let otaCachePaths: [String]
    public let leftoverCachePaths: [String]

    public init(
        safariCachePaths: [String],
        generalCachePaths: [String],
        temporaryDirectoryPath: String,
        otaCachePaths: [String],
        leftoverCachePaths: [String]
    ) {
        self.safariCachePaths = safariCachePaths
        self.generalCachePaths = generalCachePaths
        self.temporaryDirectoryPath = temporaryDirectoryPath
        self.otaCachePaths = otaCachePaths
        self.leftoverCachePaths = leftoverCachePaths
    }
}

public struct CleanerPathGroup: Equatable {
    public let category: CleanerCategory
    public let paths: [String]

    public init(category: CleanerCategory, paths: [String]) {
        self.category = category
        self.paths = paths
    }
}

public enum CleanerPathCollector {
    private static let protectedPaths: Set<String> = [
        "/",
        "/var",
        "/private",
        "/private/var",
        "/var/mobile",
        "/private/var/mobile",
        "/var/mobile/Library",
        "/private/var/mobile/Library",
        "/var/mobile/Containers",
        "/private/var/mobile/Containers",
        "/System",
        "/Library",
        "/Applications",
        "/usr",
        "/bin",
        "/sbin",
        "/etc",
        "/dev",
    ]

    /// Rejects empty, relative, parent-traversal, non-path error messages, and
    /// broad system/root directories before passing paths to root removal.
    public static func isSafePath(_ path: String) -> Bool {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.hasPrefix("/"),
              !trimmed.split(separator: "/").contains("..") else {
            return false
        }
        let standardized = (trimmed as NSString).standardizingPath
        return !protectedPaths.contains(standardized)
    }

    /// Ordered deletion plan matching the legacy cleanProcess sequence:
    /// Safari, General caches, OTA, Custom paths, App leftovers.
    ///
    /// Every selected category produces a group even when it has no paths
    /// (for example custom paths with an empty list), so the deletion service
    /// can keep the original per-category progress steps.
    public static func collectPlan(
        selection: CleanerSelection,
        includeTemporaryDirectory: Bool,
        catalog: CleanerPathCatalog,
        customPaths: [String]
    ) -> [CleanerPathGroup] {
        var plan: [CleanerPathGroup] = []

        if selection.safari {
            plan.append(CleanerPathGroup(category: .safari, paths: catalog.safariCachePaths))
        }
        if selection.appCaches {
            var paths = catalog.generalCachePaths
            if includeTemporaryDirectory {
                paths.append(catalog.temporaryDirectoryPath)
            }
            plan.append(CleanerPathGroup(category: .generalCaches, paths: paths))
        }
        if selection.otaCaches {
            plan.append(CleanerPathGroup(category: .otaCaches, paths: catalog.otaCachePaths))
        }
        if selection.customPaths {
            plan.append(CleanerPathGroup(category: .customPaths, paths: customPaths))
        }
        if selection.leftoverCaches {
            plan.append(CleanerPathGroup(category: .leftoverCaches, paths: catalog.leftoverCachePaths))
        }

        return plan
    }
}
