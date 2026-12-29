//
//  NotchHomeLayoutTests.swift
//  boringNotchTests
//

import XCTest

@testable import boringNotch

final class NotchHomeLayoutTests: XCTestCase {
    private func layout(
        option: Bool = true, closed: Bool = true, agents: Bool = false, calendar: Bool = true, camera: Bool = false
    ) -> NotchHomeLayout {
        NotchHomeLayout(
            hidesPlayerWhenAppClosed: option,
            isMusicAppClosed: closed,
            showsAgents: agents,
            showsCalendar: calendar,
            showsCamera: camera
        )
    }

    func testOthersTakeThePlayersSpaceWhenTheMusicAppIsClosed() {
        XCTAssertEqual(layout().zones, [.calendar])
        XCTAssertEqual(layout().width(of: .calendar), openNotchContentWidth)
        XCTAssertEqual(layout(agents: true).zones, [.agents, .calendar])
        XCTAssertEqual(layout(agents: true, calendar: false).zones, [.agents])
        XCTAssertEqual(layout(agents: true, calendar: false).width(of: .agents), openNotchContentWidth)
    }

    func testPlayerStaysUnlessEveryConditionIsMet() {
        XCTAssertTrue(layout(option: false).showsPlayer)
        XCTAssertTrue(layout(closed: false).showsPlayer)
        XCTAssertTrue(layout(calendar: false).showsPlayer, "the notch must not end up empty")
    }

    func testZonesInOrder() {
        XCTAssertEqual(layout(closed: false, agents: true).zones, [.music, .agents, .calendar])
        XCTAssertEqual(layout(closed: false, agents: true, calendar: false).zones, [.music, .agents])
        XCTAssertEqual(layout(closed: false).zones, [.music, .calendar])
        XCTAssertEqual(layout(closed: false, agents: true, calendar: false, camera: true).zones, [.music, .agents, .camera])
        XCTAssertEqual(layout(closed: false, agents: true, camera: true).zones, [.music, .calendar, .camera],
                       "four zones do not fit")
    }

    func testCalendarKeepsItsUsualWidthNextToThePlayerAlone() {
        XCTAssertEqual(layout(closed: false).width(of: .calendar), 215)
        XCTAssertGreaterThanOrEqual(layout(closed: false).width(of: .music), NotchHomeLayout.widePlayerWidth)
    }

    func testZonesFillTheNotchAndFitTheirContent() {
        for option in [true, false] {
            for agents in [true, false] {
                for calendar in [true, false] {
                    for camera in [true, false] {
                        let layout = layout(option: option, agents: agents, calendar: calendar, camera: camera)
                        let zones = layout.zones
                        XCTAssertFalse(zones.isEmpty)
                        let used = zones.reduce(0) { $0 + layout.width(of: $1) }
                            + CGFloat(zones.count - 1) * NotchHomeLayout.separatorSpace
                        XCTAssertEqual(used, openNotchContentWidth, accuracy: 0.01, "\(zones)")
                        // Five controls: four of 30 points and a larger one of 40.
                        if zones.contains(.music) { XCTAssertGreaterThanOrEqual(layout.width(of: .music), 160) }
                    }
                }
            }
        }
    }

    func testTabsNeverReachTheNotch() {
        // 185 points is the notch of a 14-inch display; scaled displays have wider ones.
        for notch: CGFloat in [185, 189, 204, 224, 260] {
            for count in 1...4 {
                let bar = TabBarLayout(tabCount: count, closedNotchWidth: notch)
                XCTAssertLessThan(bar.totalWidth, (openNotchContentWidth - notch) / 2, "\(count) tabs, notch \(notch)")
                XCTAssertGreaterThanOrEqual(bar.iconWidth, 28)
            }
        }
        XCTAssertTrue(TabBarLayout(tabCount: 4, closedNotchWidth: 189).showsLabel)
    }
}
