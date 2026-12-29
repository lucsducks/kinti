//
//  NotchHomeLayoutTests.swift
//  boringNotchTests
//

import XCTest

@testable import boringNotch

final class NotchHomeLayoutTests: XCTestCase {
    private func layout(option: Bool = true, closed: Bool = true, calendar: Bool = true, camera: Bool = false) -> NotchHomeLayout {
        NotchHomeLayout(
            hidesPlayerWhenAppClosed: option,
            isMusicAppClosed: closed,
            showsCalendar: calendar,
            showsCamera: camera
        )
    }

    func testCalendarTakesThePlayersSpaceWhenTheMusicAppIsClosed() {
        XCTAssertFalse(layout().showsPlayer)
        XCTAssertNil(layout().calendarWidth)
    }

    func testPlayerStaysUnlessEveryConditionIsMet() {
        XCTAssertTrue(layout(option: false).showsPlayer)
        XCTAssertTrue(layout(closed: false).showsPlayer)
        XCTAssertTrue(layout(calendar: false).showsPlayer, "the notch must not end up empty")
    }

    func testCalendarKeepsItsUsualWidthNextToThePlayer() {
        XCTAssertEqual(layout(closed: false).calendarWidth, 215)
        XCTAssertEqual(layout(closed: false, camera: true).calendarWidth, 170)
    }
}
