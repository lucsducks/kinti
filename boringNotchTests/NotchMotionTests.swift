//
//  NotchMotionTests.swift
//  boringNotchTests
//
//  Sizes, the bubble, and what reacts to the pointer.
//

import Defaults
import SwiftUI
import XCTest

@testable import boringNotch

@MainActor
final class NotchMotionTests: XCTestCase {
    // MARK: - Springs

    /// How far a spring gets past its target, as a share of the way.
    private func overshoot(_ spring: NotchMotion.Spring) -> Double {
        let spring = Spring(response: spring.response, dampingRatio: spring.damping)
        return (0...600).map { spring.value(target: 1.0, time: Double($0) / 300) }.max().map { $0 - 1 } ?? 0
    }

    func testOpeningBouncesALittleAndClosingDoesNot() {
        XCTAssertGreaterThan(overshoot(NotchMotion.opening), 0.005)
        XCTAssertLessThan(overshoot(NotchMotion.opening), 0.03)
        XCTAssertLessThan(overshoot(NotchMotion.closing), 0.001)
        // The bounce stays within the window.
        let way = openNotchSize.width - 185
        XCTAssertLessThan(way * overshoot(NotchMotion.opening) / 2, openNotchSideRoom)
        XCTAssertLessThan(openNotchSize.height * (1 + overshoot(NotchMotion.opening)), windowSize.height)
    }

    func testContentLeavesBeforeOtherContentComes() {
        XCTAssertLessThanOrEqual(NotchMotion.exitDuration, NotchMotion.entranceDelay(step: 0, growing: false))
        XCTAssertLessThan(NotchMotion.exitDuration, NotchMotion.entranceDelay(step: 0, growing: true))
        XCTAssertEqual(NotchMotion.entranceDelay(step: 1, growing: true), 0.113, accuracy: 0.0001)
        XCTAssertEqual(
            NotchMotion.entranceDelay(step: 40, growing: true),
            NotchMotion.entranceDelay(step: NotchMotion.maximumEntranceStep, growing: true),
            "long lists do not lag behind"
        )
    }

    func testTheShapeDoesNotMoveWhenLessMotionIsWanted() {
        XCTAssertNil(NotchMotion.shape(growing: true, reduceMotion: true))
        XCTAssertNil(NotchMotion.shape(growing: false, reduceMotion: true))
        let previous = Defaults[.enableOpeningAnimation]
        defer { Defaults[.enableOpeningAnimation] = previous }
        Defaults[.enableOpeningAnimation] = true
        XCTAssertNotNil(NotchMotion.shape(growing: true, reduceMotion: false))
        Defaults[.enableOpeningAnimation] = false
        XCTAssertNil(NotchMotion.shape(growing: true, reduceMotion: false))
    }

    // MARK: - Heights

    func testEachSectionIsAsTallAsItNeeds() {
        func height(_ section: NotchSizing.Section) -> CGFloat { NotchSizing.openHeight(section, closedHeight: 33) }
        XCTAssertEqual(height(.home), openNotchSize.height)
        XCTAssertLessThan(height(.shelf(isEmpty: true)), height(.shelf(isEmpty: false)))
        XCTAssertLessThan(height(.agents(activities: 3, limits: 2)), height(.agents(activities: 4, limits: 2)))
        XCTAssertEqual(height(.agents(activities: 0, limits: 0)), height(.agents(activities: 1, limits: 0)), accuracy: 1)
        // Five rows of agents, four notes and three timers are there without scrolling.
        XCTAssertLessThan(NotchSizing.contentHeight(.agents(activities: 5, limits: 0)), NotchSizing.maximumContentHeight)
        XCTAssertLessThan(NotchSizing.contentHeight(.notes(count: 4)), NotchSizing.maximumContentHeight)
        XCTAssertLessThan(NotchSizing.contentHeight(.timer(rows: 3)), NotchSizing.maximumContentHeight)
        XCTAssertLessThan(height(.timer(rows: 0)), height(.timer(rows: 1)))
        XCTAssertLessThan(height(.notes(count: 3)), height(.notes(count: 4)))
        for closedHeight: CGFloat in [0, 15, 33, 38, 43] {
            for section in [NotchSizing.Section.home, .stats, .shelf(isEmpty: true), .shelf(isEmpty: false),
                            .agents(activities: 40, limits: 9), .notes(count: 0), .notes(count: 200), .timer(rows: 9)] {
                let height = NotchSizing.openHeight(section, closedHeight: closedHeight)
                XCTAssertLessThanOrEqual(height, openNotchSize.height, "\(section) at \(closedHeight)")
                XCTAssertGreaterThan(height, 100)
            }
        }
    }

    // MARK: - Bubble and pointer

    private func outline(bubble: CGFloat = 0, width: CGFloat = 257, revealed: NotchSide? = nil) -> NotchOutline {
        NotchOutline(
            metrics: NotchMetrics(width: width, height: 33, topRadius: 6, bottomRadius: 14, bubble: bubble),
            bubble: NotchBubbleMetrics(notchHeight: 33), canvasWidth: windowSize.width,
            extents: NotchExtents(left: 92, right: 92), revealed: revealed
        )
    }

    private func reacts(_ outline: NotchOutline, x: CGFloat, y: CGFloat = 16) -> Bool {
        outline.sensitivePath.contains(CGPoint(x: windowSize.width / 2 + x, y: y))
    }

    func testOnlyWhatIsVisibleReacts() {
        let alone = outline()
        XCTAssertTrue(reacts(alone, x: 0))
        XCTAssertTrue(reacts(alone, x: 127))
        XCTAssertFalse(reacts(alone, x: 130))
        XCTAssertFalse(reacts(alone, x: 0, y: 34))

        let out = outline(bubble: 1)
        XCTAssertFalse(reacts(out, x: 132), "the gap lets clicks through")
        XCTAssertTrue(reacts(out, x: 168))
        XCTAssertFalse(reacts(out, x: 168, y: 32))
        XCTAssertFalse(reacts(out, x: 202))
        XCTAssertFalse(reacts(out, x: -168), "there is none on the left")
    }

    func testTheAreaFollowsTheShapeOnItsWay() {
        for progress in stride(from: 0.0, through: 1, by: 0.1) {
            let width = 257 + (640 - 257) * progress
            let moving = outline(bubble: 1 - progress, width: width)
            XCTAssertTrue(reacts(moving, x: width / 2 - 1))
            if let bubble = moving.bubbleRect {
                XCTAssertTrue(moving.sensitivePath.contains(CGPoint(x: bubble.midX, y: bubble.midY)))
                XCTAssertFalse(moving.sensitivePath.contains(CGPoint(x: max(bubble.maxX, moving.notchRect.maxX) + 1, y: bubble.midY)))
            } else {
                XCTAssertFalse(reacts(moving, x: width / 2 + 1))
            }
        }
        XCTAssertNil(outline(bubble: 0).bubbleRect, "nothing is left of it inside the notch")
        XCTAssertLessThan(outline(bubble: 0.02).bubbleFrame.maxX, outline(bubble: 1).bubbleFrame.minX + 10)
    }

    func testASideDrawnBackDoesNotReact() {
        let right = outline(revealed: .right)
        XCTAssertFalse(reacts(right, x: 100))
        XCTAssertTrue(reacts(right, x: -100))
    }

    func testTheBubbleStaysOffMenuBarItems() {
        let bubble = NotchBubbleMetrics(notchHeight: 33)
        let reach = NotchOutline.bubbleSpan(notchWidth: 257, bubble: bubble)
        XCTAssertEqual(reach, 136.5...200.5)
        func bar(items: [NotchSurroundings.Span], menus: [NotchSurroundings.Span] = []) -> NotchSurroundings {
            NotchSurroundings(center: 756, notch: .init(minX: 664, maxX: 848), items: items, menus: menus)
        }
        let span = NotchSurroundings.Span(minX: 756 + reach.lowerBound, maxX: 756 + reach.upperBound)
        XCTAssertTrue(NotchAvoidance.isFree(span, in: bar(items: [.init(minX: 1_000, maxX: 1_030)])))
        XCTAssertFalse(NotchAvoidance.isFree(span, in: bar(items: [.init(minX: 940, maxX: 970)])))
        XCTAssertFalse(NotchAvoidance.isFree(span, in: bar(items: [], menus: [.init(minX: 880, maxX: 900)])))
        XCTAssertTrue(NotchAvoidanceController(source: EmptySource()).hasRoom(for: reach, screenUUID: "unknown"))
    }

    func testTheBubbleOnlyShowsWhatMatters() {
        func agent(_ id: String, _ state: AgentActivityState) -> LiveActivityItem {
            .agent(AgentActivity(id: id, source: "codex", project: id, state: state, updatedAt: .now))
        }
        let waiting = agent("a", .waiting), done = agent("b", .done)
        XCTAssertNil(NotchBubble.second(in: [], selected: 0))
        XCTAssertNil(NotchBubble.second(in: [waiting], selected: 0))
        XCTAssertNil(NotchBubble.second(in: [waiting, .music], selected: 0), "music is no news")
        XCTAssertNil(NotchBubble.second(in: [done, .music], selected: 1))
        XCTAssertEqual(NotchBubble.second(in: [waiting, .music], selected: 1), waiting)
        XCTAssertEqual(NotchBubble.second(in: [done, waiting, .music], selected: 2), waiting)
    }
}

@MainActor
private struct EmptySource: MenuBarSource {
    func isAuthorized() async -> Bool { false }
    func readSurroundings() async -> [String: NotchSurroundings] { [:] }
}
