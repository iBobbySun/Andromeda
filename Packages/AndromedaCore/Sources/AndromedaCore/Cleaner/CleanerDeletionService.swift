//
//  CleanerDeletionService.swift
//  AndromedaCore
//
//  Runs a Cleaner deletion plan through an injectable remover so the ordering,
//  progress reporting and failure short-circuiting can be unit tested.
//

import Foundation

/// Removes the contents of a directory. The app implementation delegates to
/// GeraniumRootHelper; tests inject a fake remover.
public protocol CleanerFileRemoving {
    /// Removes everything inside `path` and recreates the directory.
    /// Returns `true` when the removal succeeded.
    func removeContents(ofPath path: String) -> Bool
}

public struct CleanerDeletionFailure: Equatable {
    public let category: CleanerCategory
    public let path: String

    public init(category: CleanerCategory, path: String) {
        self.category = category
        self.path = path
    }
}

public enum CleanerDeletionOutcome: Equatable {
    case completed
    case failed(CleanerDeletionFailure)
}

public struct CleanerDeletionService {
    public init() {}

    /// Runs `plan` in order. Progress values mirror the legacy cleanProcess:
    /// Safari 0.1 per path (skipped 0.2), General 0.3 per path then 0.4
    /// (skipped 0.5), OTA 0.6 per path then 0.6 (skipped 0.6), Custom 0.7 per
    /// path then 0.7 (skipped 0.8), Leftovers 0.8 per path then 0.9
    /// (skipped 0.9). Any removal failure reports -99 and stops immediately.
    public func run(
        plan: [CleanerPathGroup],
        remover: CleanerFileRemoving,
        progress: (Double) -> Void
    ) -> CleanerDeletionOutcome {
        if let group = self.group(.safari, in: plan) {
            if let failure = delete(group, using: remover, progress: progress, step: 0.1) {
                return failure
            }
        } else {
            progress(0.2)
        }

        if let group = self.group(.generalCaches, in: plan) {
            if let failure = delete(group, using: remover, progress: progress, step: 0.3) {
                return failure
            }
            progress(0.4)
        } else {
            progress(0.5)
        }

        if let group = self.group(.otaCaches, in: plan) {
            if let failure = delete(group, using: remover, progress: progress, step: 0.6) {
                return failure
            }
            progress(0.6)
        } else {
            progress(0.6)
        }

        if let group = self.group(.customPaths, in: plan) {
            if let failure = delete(group, using: remover, progress: progress, step: 0.7) {
                return failure
            }
            progress(0.7)
        } else {
            progress(0.8)
        }

        if let group = self.group(.leftoverCaches, in: plan) {
            if let failure = delete(group, using: remover, progress: progress, step: 0.8) {
                return failure
            }
            progress(0.9)
        } else {
            progress(0.9)
        }

        return .completed
    }

    private func group(_ category: CleanerCategory, in plan: [CleanerPathGroup]) -> CleanerPathGroup? {
        plan.first { $0.category == category }
    }

    private func delete(
        _ group: CleanerPathGroup,
        using remover: CleanerFileRemoving,
        progress: (Double) -> Void,
        step: Double
    ) -> CleanerDeletionOutcome? {
        for path in group.paths {
            if !remover.removeContents(ofPath: path) {
                progress(-99)
                return .failed(CleanerDeletionFailure(category: group.category, path: path))
            }
            progress(step)
        }
        return nil
    }
}
