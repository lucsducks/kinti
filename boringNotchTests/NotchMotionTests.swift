//
//  NotchMotionTests.swift
//  boringNotchTests
//
//  Springs, and what reacts to the pointer with the bar and without.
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
        XCTAssertLessThan(openNotchSize.height * (1 + overshoot(NotchMotion.opening)) + SectionBarMetrics.reach, windowSize.height)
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

    // MARK: - Pointer

    private let bar = SectionBarMetrics.size(buttons: 6)

    private func closed(width: CGFloat = 274, revealed: NotchSide? = nil) -> NotchOutline {
        NotchOutline(
            metrics: NotchMetrics(width: width, height: 33, topRadius: 6, bottomRadius: 14), canvasWidth: windowSize.width,
            extents: NotchExtents(left: 92, right: 92), revealed: revealed
        )
    }

    private func open(progress: CGFloat = 1) -> NotchOutline {
        NotchOutline(
            metrics: NotchMetrics(width: 274 + 166 * progress, height: 33 + 145 * progress, topRadius: 10, bottomRadius: 26, bar: progress),
            barSize: bar, canvasWidth: windowSize.width
        )
    }

    private func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: windowSize.width / 2 + x, y: y) }

    func testOnlyWhatIsVisibleTakesClicks() {
        let notch = closed()
        XCTAssertTrue(notch.sensitivePath.contains(at(0, 16)))
        XCTAssertTrue(notch.sensitivePath.contains(at(136, 16)))
        XCTAssertFalse(notch.sensitivePath.contains(at(139, 16)))
        XCTAssertFalse(notch.sensitivePath.contains(at(0, 34)))

        let panel = open()
        XCTAssertTrue(panel.sensitivePath.contains(at(0, 177)))
        XCTAssertFalse(panel.sensitivePath.contains(at(0, 183)), "clicks between the panel and the bar go to the app behind")
        XCTAssertTrue(panel.sensitivePath.contains(at(0, 206)))
        XCTAssertFalse(panel.sensitivePath.contains(at(bar.width / 2 + 3, 206)))
        XCTAssertFalse(panel.sensitivePath.contains(at(0, 178 + SectionBarMetrics.reach + 2)))
    }

    func testThePointerGetsFromThePanelToTheBar() {
        let area = open().hoverArea
        for y in stride(from: 0, through: 178 + SectionBarMetrics.reach - 1, by: 2) as StrideThrough<CGFloat> {
            XCTAssertTrue(area.contains(at(0, y)), "\(y)")
        }
        XCTAssertFalse(area.contains(at(bar.width / 2 + 5, 190)), "only right below it")
        XCTAssertFalse(area.contains(at(0, 178 + SectionBarMetrics.reach + 2)))
    }

    func testNothingReactsWhereTheBarWouldBe() {
        for outline in [closed(), closed(width: 286)] {
            XCTAssertNil(outline.barRect)
            for y: CGFloat in [40, 60, 183, 206] {
                XCTAssertFalse(outline.hoverArea.contains(at(0, y)))
                XCTAssertFalse(outline.sensitivePath.contains(at(0, y)))
            }
            XCTAssertFalse(outline.hoverArea.contains(at(150, 10)))
        }
        // As soon as it is to close, `barSize` is zero whatever is still moving.
        var closing = open(progress: 0.8)
        closing.barSize = .zero
        XCTAssertNil(closing.barRect)
        XCTAssertNil(closing.hoverArea.bridge)
    }

    func testTheAreaFollowsTheShapeOnItsWay() {
        for progress in stride(from: 0.0, through: 1, by: 0.1) as StrideThrough<CGFloat> {
            let moving = open(progress: progress)
            let rect = moving.notchRect
            XCTAssertTrue(moving.sensitivePath.contains(CGPoint(x: rect.maxX - 1, y: 16)))
            XCTAssertFalse(moving.sensitivePath.contains(CGPoint(x: rect.maxX + 1, y: 16)))
            if let bar = moving.barRect { XCTAssertEqual(bar.minY, rect.maxY + SectionBarMetrics.gap, accuracy: 0.01) }
        }
    }

    func testASideDrawnBackDoesNotReact() {
        let right = closed(revealed: .right)
        XCTAssertFalse(right.sensitivePath.contains(at(100, 16)))
        XCTAssertTrue(right.sensitivePath.contains(at(-100, 16)))
    }
}
