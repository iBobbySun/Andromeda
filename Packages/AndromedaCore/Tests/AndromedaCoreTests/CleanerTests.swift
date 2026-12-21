import XCTest
@testable import AndromedaCore

final class CleanerTests: XCTestCase {

    private let catalog = CleanerPathCatalog(
        safariCachePaths: ["/var/safari/cache", "/var/safari/image-cache"],
        generalCachePaths: ["/var/log", "/var/mobile/photo-cache"],
        temporaryDirectoryPath: "/var/tmp/",
        otaCachePaths: ["/var/ota"],
        leftoverCachePaths: ["/var/yt", "/var/tiktok"]
    )

    private final class FakeRemover: CleanerFileRemoving {
        var removed: [String] = []
        var failingPaths: Set<String> = []

        func removeContents(ofPath path: String) -> Bool {
            removed.append(path)
            return !failingPaths.contains(path)
        }
    }

    private func categories(_ plan: [CleanerPathGroup]) -> [CleanerCategory] {
        plan.map(\.category)
    }

    // MARK: - Path collection

    func testCollectPlanIncludesAllSelectedCategoriesInLegacyOrder() {
        let selection = CleanerSelection(
            safari: true,
            appCaches: true,
            otaCaches: true,
            leftoverCaches: true,
            customPaths: true
        )

        let plan = CleanerPathCollector.collectPlan(
            selection: selection,
            includeTemporaryDirectory: true,
            catalog: catalog,
            customPaths: ["/custom/a", "/custom/b"]
        )

        XCTAssertEqual(categories(plan), [.safari, .generalCaches, .otaCaches, .customPaths, .leftoverCaches])
        XCTAssertEqual(plan[0].paths, catalog.safariCachePaths)
        XCTAssertEqual(plan[1].paths, catalog.generalCachePaths + ["/var/tmp/"])
        XCTAssertEqual(plan[2].paths, catalog.otaCachePaths)
        XCTAssertEqual(plan[3].paths, ["/custom/a", "/custom/b"])
        XCTAssertEqual(plan[4].paths, catalog.leftoverCachePaths)
    }

    func testCollectPlanExcludesTemporaryDirectoryWhenSafeCleanIsOn() {
        let selection = CleanerSelection(appCaches: true)
        let plan = CleanerPathCollector.collectPlan(
            selection: selection,
            includeTemporaryDirectory: false,
            catalog: catalog,
            customPaths: []
        )

        XCTAssertEqual(plan.count, 1)
        XCTAssertEqual(plan[0].category, .generalCaches)
        XCTAssertEqual(plan[0].paths, catalog.generalCachePaths)
        XCTAssertFalse(plan[0].paths.contains("/var/tmp/"))
    }

    func testCollectPlanKeepsEmptySelectedCustomPathsGroup() {
        let selection = CleanerSelection(customPaths: true)
        let plan = CleanerPathCollector.collectPlan(
            selection: selection,
            includeTemporaryDirectory: true,
            catalog: catalog,
            customPaths: []
        )

        XCTAssertEqual(plan, [CleanerPathGroup(category: .customPaths, paths: [])])
    }

    func testCollectPlanWithEmptySelectionIsEmpty() {
        let plan = CleanerPathCollector.collectPlan(
            selection: CleanerSelection(),
            includeTemporaryDirectory: true,
            catalog: catalog,
            customPaths: ["/custom/a"]
        )
        XCTAssertTrue(CleanerSelection().isEmpty)
        XCTAssertTrue(plan.isEmpty)
    }

    // MARK: - Deletion service

    func testDeletionRunsFullPlanAndReportsLegacyProgress() {
        let selection = CleanerSelection(
            safari: true,
            appCaches: true,
            otaCaches: true,
            leftoverCaches: true,
            customPaths: true
        )
        let plan = CleanerPathCollector.collectPlan(
            selection: selection,
            includeTemporaryDirectory: false,
            catalog: catalog,
            customPaths: ["/custom/a"]
        )
        let remover = FakeRemover()
        var progress: [Double] = []

        let outcome = CleanerDeletionService().run(plan: plan, remover: remover, progress: { progress.append($0) })

        XCTAssertEqual(outcome, .completed)
        XCTAssertEqual(remover.removed, plan.flatMap(\.paths))
        XCTAssertEqual(progress, [
            0.1, 0.1,
            0.3, 0.3, 0.4,
            0.6, 0.6,
            0.7, 0.7,
            0.8, 0.8, 0.9,
        ])
    }

    func testDeletionReportsSkippedCategorySteps() {
        let plan = CleanerPathCollector.collectPlan(
            selection: CleanerSelection(safari: true),
            includeTemporaryDirectory: true,
            catalog: catalog,
            customPaths: []
        )
        let remover = FakeRemover()
        var progress: [Double] = []

        let outcome = CleanerDeletionService().run(plan: plan, remover: remover, progress: { progress.append($0) })

        XCTAssertEqual(outcome, .completed)
        XCTAssertEqual(remover.removed, catalog.safariCachePaths)
        XCTAssertEqual(progress, [0.1, 0.1, 0.5, 0.6, 0.8, 0.9])
    }

    func testDeletionWithEmptySelectedCustomPathsStillReportsStep() {
        let plan = CleanerPathCollector.collectPlan(
            selection: CleanerSelection(customPaths: true),
            includeTemporaryDirectory: true,
            catalog: catalog,
            customPaths: []
        )
        let remover = FakeRemover()
        var progress: [Double] = []

        let outcome = CleanerDeletionService().run(plan: plan, remover: remover, progress: { progress.append($0) })

        XCTAssertEqual(outcome, .completed)
        XCTAssertTrue(remover.removed.isEmpty)
        XCTAssertEqual(progress, [0.2, 0.5, 0.6, 0.7, 0.9])
    }

    func testDeletionWithEmptySelectionReportsAllSkippedSteps() {
        let remover = FakeRemover()
        var progress: [Double] = []

        let outcome = CleanerDeletionService().run(plan: [], remover: remover, progress: { progress.append($0) })

        XCTAssertEqual(outcome, .completed)
        XCTAssertTrue(remover.removed.isEmpty)
        XCTAssertEqual(progress, [0.2, 0.5, 0.6, 0.8, 0.9])
    }

    func testDeletionStopsOnFirstFailureAndReportsMinus99() {
        let plan = CleanerPathCollector.collectPlan(
            selection: CleanerSelection(safari: true, appCaches: true),
            includeTemporaryDirectory: true,
            catalog: catalog,
            customPaths: []
        )
        let remover = FakeRemover()
        remover.failingPaths = ["/var/safari/image-cache"]
        var progress: [Double] = []

        let outcome = CleanerDeletionService().run(plan: plan, remover: remover, progress: { progress.append($0) })

        XCTAssertEqual(outcome, .failed(CleanerDeletionFailure(category: .safari, path: "/var/safari/image-cache")))
        XCTAssertEqual(remover.removed, ["/var/safari/cache", "/var/safari/image-cache"])
        XCTAssertEqual(progress, [0.1, -99])
    }

    func testDeletionReportsLeftoverFailure() {
        let plan = CleanerPathCollector.collectPlan(
            selection: CleanerSelection(leftoverCaches: true),
            includeTemporaryDirectory: true,
            catalog: catalog,
            customPaths: []
        )
        let remover = FakeRemover()
        remover.failingPaths = ["/var/tiktok"]
        var progress: [Double] = []

        let outcome = CleanerDeletionService().run(plan: plan, remover: remover, progress: { progress.append($0) })

        XCTAssertEqual(outcome, .failed(CleanerDeletionFailure(category: .leftoverCaches, path: "/var/tiktok")))
        XCTAssertEqual(remover.removed, ["/var/yt", "/var/tiktok"])
        XCTAssertEqual(progress, [0.2, 0.5, 0.6, 0.8, 0.8, -99])
    }

    // MARK: - Path safety

    func testIsSafePathRejectsDangerousAndInvalidPaths() {
        let rejected = [
            "",
            "   ",
            "/",
            "/var",
            "/var/",
            "/var/mobile",
            "/var/mobile/",
            "/private/var/mobile",
            "/var/mobile/Library",
            "/var/mobile/Containers",
            "/VAR/MOBILE/LIBRARY",
            "/var/mobile/Library/Preferences",
            "/var/mobile/Library/Preferences/com.apple.foo.plist",
            "/var/mobile/Library/SpringBoard",
            "/private/var/db",
            "/var/db/com.apple.xpc.launchd/disabled.plist",
            "/var/mobile/Containers/Data",
            "/var/mobile/Containers/Data/Application",
            "/var/mobile/Containers/Data/Application/ABCDEF",
            "/var/mobile/Containers/Shared/AppGroup/ABCDEF",
            "/System",
            "/System/Library",
            "/Library",
            "/Library/Preferences",
            "/Applications",
            "/usr",
            "/bin",
            "/sbin",
            "/etc",
            "/dev",
            "relative/path",
            "/var/tmp/../..",
            "App com.foo cannot be found, is a system app, or is not installed.",
        ]
        for path in rejected {
            XCTAssertFalse(CleanerPathCollector.isSafePath(path), "Expected unsafe: \(path)")
        }

        let accepted = [
            "/var/tmp/",
            "/var/log/",
            "/var/logs/",
            "/var/mobile/Library/Caches/",
            "/var/mobile/Library/Logs/",
            "/var/mobile/Library/Mail/MessageData",
            "/var/mobile/Containers/Data/Application/ABCDEF/Library/Caches/",
            "/var/MobileSoftwareUpdate/MobileAsset/AssetsV2/com_apple_MobileAsset_SoftwareUpdate/",
            "/custom/a",
        ]
        for path in accepted {
            XCTAssertTrue(CleanerPathCollector.isSafePath(path), "Expected safe: \(path)")
        }
    }

    func testIsSafePathRejectsSymlinkToProtectedDirectory() throws {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory
            .appendingPathComponent("andromeda-cleaner-test-\(UUID().uuidString)")
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: directory) }

        let link = directory.appendingPathComponent("etc-link")
        try fileManager.createSymbolicLink(
            at: link,
            withDestinationURL: URL(fileURLWithPath: "/etc")
        )
        XCTAssertFalse(CleanerPathCollector.isSafePath(link.path))
    }
}
