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
        "/var/mobile/library",
        "/private/var/mobile/library",
        "/var/mobile/containers",
        "/private/var/mobile/containers",
        "/var/mobile/containers/data",
        "/private/var/mobile/containers/data",
        "/var/mobile/containers/data/application",
        "/private/var/mobile/containers/data/application",
        "/var/mobile/containers/shared",
        "/private/var/mobile/containers/shared",
        "/var/mobile/containers/shared/appgroup",
        "/private/var/mobile/containers/shared/appgroup",
        "/var/mobile/containers/bundle",
        "/private/var/mobile/containers/bundle",
        "/var/mobile/containers/bundle/application",
        "/private/var/mobile/containers/bundle/application",
        "/system",
        "/library",
        "/applications",
        "/usr",
        "/bin",
        "/sbin",
        "/etc",
        "/dev",
    ]

    /// Paths whose descendants are never valid cleanup targets.
    private static let protectedPrefixes: [String] = [
        "/system",
        "/private/system",
        "/library",
        "/private/library",
        "/applications",
        "/private/applications",
        "/usr",
        "/private/usr",
        "/bin",
        "/private/bin",
        "/sbin",
        "/private/sbin",
        "/etc",
        "/private/etc",
        "/dev",
        "/private/dev",
        "/var/db",
        "/private/var/db",
        "/var/keychains",
        "/private/var/keychains",
        "/var/mobile/library/preferences",
        "/private/var/mobile/library/preferences",
        "/var/mobile/library/springboard",
        "/private/var/mobile/library/springboard",
        "/var/mobile/library/keychains",
        "/private/var/mobile/library/keychains",
        "/var/mobile/library/sms",
        "/private/var/mobile/library/sms",
        "/var/mobile/library/addressbook",
        "/private/var/mobile/library/addressbook",
        "/var/mobile/library/callhistory",
        "/private/var/mobile/library/callhistory",
        "/var/mobile/library/accounts",
        "/private/var/mobile/library/accounts",
    ]

    private static let containerRootPrefixes: [String] = [
        "/var/mobile/containers/data/application/",
        "/private/var/mobile/containers/data/application/",
        "/var/mobile/containers/shared/appgroup/",
        "/private/var/mobile/containers/shared/appgroup/",
    ]

    /// Rejects empty, relative, parent-traversal, non-path error messages,
    /// broad system/root directories and sensitive system subtrees before
    /// passing paths to root removal. Symlinked paths are resolved and compared
    /// case-insensitively as well.
    public static func isSafePath(_ path: String) -> Bool {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.hasPrefix("/"),
              !trimmed.split(separator: "/").contains("..") else {
            return false
        }
        let standardized = (trimmed as NSString).standardizingPath
        let resolved = (standardized as NSString).resolvingSymlinksInPath
        for candidate in [standardized, resolved] {
            let normalized = candidate.lowercased()
            if protectedPaths.contains(normalized) {
                return false
            }
            if protectedPrefixes.contains(where: { normalized == $0 || normalized.hasPrefix($0 + "/") }) {
                return false
            }
            for prefix in containerRootPrefixes where normalized.hasPrefix(prefix) {
                let remainder = normalized
                    .dropFirst(prefix.count)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if remainder.isEmpty || !remainder.contains("/") {
                    return false
                }
            }
        }
        return true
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
