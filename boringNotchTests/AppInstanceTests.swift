//
//  AppInstanceTests.swift
//  boringNotchTests
//

import AppKit
import Defaults
import XCTest

@testable import boringNotch

@MainActor
final class AppInstanceTests: XCTestCase {
    private typealias Copy = AppInstance.Copy
    private var copies: [Copy] = []
    private let old = Copy(pid: 900, launchDate: Date(timeIntervalSince1970: 100))
    private let new = Copy(pid: 20, launchDate: Date(timeIntervalSince1970: 200))

    private func instance(_ own: Copy, grace: Duration = .milliseconds(500), isTestHost: Bool = false) -> AppInstance {
        AppInstance(isTestHost: isTestHost, gracePeriod: grace, own: own, others: { [unowned self] in copies })
    }

    func testAloneItStartsAtOnce() {
        copies = [new]
        let instance = instance(new)
        XCTAssertFalse(instance.showsMenuBarIcon(isWanted: true), "not known yet")
        var decided: AppInstance.Role?
        instance.decide { decided = $0 }
        XCTAssertEqual(decided, .only)
        XCTAssertTrue(instance.showsMenuBarIcon(isWanted: true))
        XCTAssertFalse(instance.showsMenuBarIcon(isWanted: false))
    }

    func testASecondCopyShowsNothingAndGivesUp() async {
        copies = [old, new]
        let instance = instance(new)
        let decided = expectation(description: "decided")
        instance.decide { role in
            XCTAssertEqual(role, .duplicate)
            decided.fulfill()
        }
        XCTAssertEqual(instance.role, .undecided)
        XCTAssertFalse(instance.showsMenuBarIcon(isWanted: true))
        let startsUpdater = await instance.isOnlyOnceDecided()
        XCTAssertFalse(startsUpdater)
        await fulfillment(of: [decided], timeout: 3)
        XCTAssertFalse(instance.showsMenuBarIcon(isWanted: true))
    }

    /// Restart, migration and updates: the old copy quits a moment later.
    func testARelaunchTakesOverWhenTheOldCopyIsGone() async {
        copies = [old, new]
        let instance = instance(new, grace: .seconds(10))
        var decided: AppInstance.Role?
        instance.decide { decided = $0 }
        XCTAssertNil(decided)
        copies = [new]
        let startsUpdater = await instance.isOnlyOnceDecided()
        XCTAssertTrue(startsUpdater)
        XCTAssertTrue(instance.showsMenuBarIcon(isWanted: true))
    }

    func testOfTwoThatStartTogetherOneStays() {
        copies = [old, new]
        let first = instance(old)
        first.decide { _ in }
        XCTAssertEqual(first.role, .only)
        let twin = Copy(pid: 901, launchDate: old.launchDate)
        XCTAssertTrue(old.isBefore(twin))
        XCTAssertFalse(twin.isBefore(old))
        XCTAssertTrue(Copy(pid: 5, launchDate: nil).isBefore(new), "better to wait than to be two")
    }

    /// The copy that runs these tests must not be seen.
    func testTheTestHostShowsNothing() {
        XCTAssertEqual(AppInstance.shared.role, .testHost)
        AppInstance.shared.decide { _ in XCTFail("starts nothing") }
        XCTAssertFalse(AppInstance.shared.showsMenuBarIcon(isWanted: true))
        let wanted = Defaults[.menubarIcon]
        defer { Defaults[.menubarIcon] = wanted }
        Defaults[.menubarIcon] = true
        RunLoop.main.run(until: .now + 0.5)
        XCTAssertTrue(Defaults[.menubarIcon], "the setting stays as it was")
        // SwiftUI keeps a window for the icon at hand, below the display.
        let icons = NSApp.windows.filter { $0.className.contains("StatusBar") }.map(\.frame)
        XCTAssertFalse(icons.contains { icon in NSScreen.screens.contains { !$0.frame.intersection(icon).isEmpty } }, "\(icons)")
    }
}
