import Foundation
import XCTest
import GridDrawCore

final class AppIconLookupTests: XCTestCase {
    func testHelperExecutableResolvesToTheParentAppBundle() {
        XCTAssertEqual(
            AppIconLookup.appBundlePath(
                containingExecutable: "/Applications/BlueStacks.app/Contents/MacOS/BlueStacks"
            ),
            "/Applications/BlueStacks.app"
        )
        XCTAssertEqual(
            AppIconLookup.appBundlePath(
                containingExecutable: "/Applications/BlueStacks Air.app/Contents/MacOS/HD-Player"
            ),
            "/Applications/BlueStacks Air.app"
        )
    }

    func testNestedHelperUsesItsOwnAppBundleBeforeTheOuterApp() {
        XCTAssertEqual(
            AppIconLookup.appBundlePath(
                containingExecutable: "/Applications/BlueStacks.app/Contents/Helpers/Instance.app/Contents/MacOS/Instance"
            ),
            "/Applications/BlueStacks.app/Contents/Helpers/Instance.app"
        )
    }

    func testPathsWithoutAnAppBundleHaveNoParentIconSource() {
        XCTAssertNil(AppIconLookup.appBundlePath(containingExecutable: "/usr/bin/true"))
        XCTAssertNil(AppIconLookup.appBundlePath(containingExecutable: ""))
    }

    func testFallbackOrderPrefersTheRunningIconThenBundleThenParentApp() {
        XCTAssertEqual(
            AppIconLookup.sources(
                bundlePath: "/Applications/BlueStacks.app",
                executablePath: "/Applications/BlueStacks.app/Contents/MacOS/BlueStacks"
            ),
            [
                .runningApplication,
                .bundleFile("/Applications/BlueStacks.app"),
                .parentApp("/Applications/BlueStacks.app"),
                .symbol
            ]
        )
        XCTAssertEqual(
            AppIconLookup.sources(
                bundlePath: nil,
                executablePath: "/Applications/BlueStacks.app/Contents/MacOS/BlueStacks"
            ),
            [
                .runningApplication,
                .parentApp("/Applications/BlueStacks.app"),
                .symbol
            ]
        )
        XCTAssertEqual(
            AppIconLookup.sources(bundlePath: nil, executablePath: nil),
            [.runningApplication, .symbol]
        )
    }

    func testAMissingLookupIsNotCachedAsABlankIcon() {
        XCTAssertFalse(AppIconLookup.shouldCache(resolved: false))
        XCTAssertTrue(AppIconLookup.shouldCache(resolved: true))
    }

    func testSameAppPathOrBundleSharesACacheIdentityAcrossProcesses() {
        let first = AppIconLookup.cacheKeys(
            pid: 11, bundleID: "com.bluestacks.air", appPath: "/Applications/BlueStacks.app"
        )
        let second = AppIconLookup.cacheKeys(
            pid: 22, bundleID: "com.bluestacks.air", appPath: "/Applications/BlueStacks.app"
        )
        XCTAssertEqual(first.shared, second.shared)
        XCTAssertNotEqual(first.process, second.process)
        XCTAssertEqual(first.shared, ["bundle:com.bluestacks.air", "path:/Applications/BlueStacks.app"])
    }
}
