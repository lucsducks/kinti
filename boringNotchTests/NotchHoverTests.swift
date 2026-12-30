//
//  NotchHoverTests.swift
//  boringNotchTests
//
//  Moves a made-up pointer over the real window and looks where the notch opens.
//

import AppKit
import Defaults
import SwiftUI
import XCTest

@testable import boringNotch

@MainActor
final class NotchHoverTests: XCTestCase {
    private var window: BoringNotchSkyLightWindow!
    private var host: NSView!
    private var model: BoringViewModel!
    private var restore: [() -> Void] = []
    private var pointer = CGPoint.zero

    private func set<T>(_ key: Defaults.Key<T>, _ value: T) {
        let previous = Defaults[key]
        restore.append { Defaults[key] = previous }
        Defaults[key] = value
    }

    override func setUp() async throws {
        let coordinator = BoringViewCoordinator.shared
        let firstLaunch = coordinator.firstLaunch
        restore.append { coordinator.firstLaunch = firstLaunch }
        coordinator.firstLaunch = false
        coordinator.helloAnimationRunning = false
        PointerIntent.location = { [weak self] in self?.pointer ?? .zero }
        restore.append { PointerIntent.location = { NSEvent.mouseLocation } }
        MusicManager.shared.destroy()
        MusicManager.shared.isPlaying = false
        MusicManager.shared.isPlayerIdle = true
        // As strict as it gets.
        set(.minimumHoverDuration, 0)
        set(.openNotchOnHover, true)
        set(.agentActivityFeedEnabled, true)
        set(.agentNoticesEnabled, true)
        set(.enableHaptics, false)
        model = BoringViewModel(camera: CameraModel())
        model.hideOnClosed = false
        window = BoringNotchSkyLightWindow(
            contentRect: CGRect(origin: CGPoint(x: -4_000, y: 0), size: windowSize),
            styleMask: [.borderless, .nonactivatingPanel, .utilityWindow, .hudWindow], backing: .buffered, defer: false
        )
        let view = NSHostingView(rootView: ContentView().environmentObject(model))
        window.contentView = view
        host = view
        window.orderFrontRegardless()
        AgentActivityFeedMonitor.shared.apply([.activity(AgentActivity(
            id: "a", source: "claude-code", project: "tienda-web", state: .waiting, updatedAt: .now
        ))])
        AgentActivityFeedMonitor.shared.dismissNotice()
        try await wait(500)
        try enter()
    }

    /// SwiftUI ignores movements until the pointer has come in.
    private func enter() throws {
        let area = try XCTUnwrap(host.trackingAreas.first)
        host.mouseEntered(with: try XCTUnwrap(NSEvent.enterExitEvent(
            with: .mouseEntered, location: CGPoint(x: windowSize.width / 2, y: 1), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
            trackingNumber: Int(bitPattern: Unmanaged.passUnretained(area).toOpaque()), userData: nil
        )))
    }

    override func tearDown() async throws {
        AgentActivityFeedMonitor.shared.apply([])
        AgentActivityFeedMonitor.shared.dismissNotice()
        window?.close()
        window = nil
        restore.reversed().forEach { $0() }
        restore = []
    }

    private func wait(_ milliseconds: Int) async throws { try await Task.sleep(for: .milliseconds(milliseconds)) }

    /// - Parameters: From the middle and the top of the notch.
    private func movePointer(_ x: CGFloat, _ y: CGFloat) throws {
        let event = try XCTUnwrap(NSEvent.mouseEvent(
            with: .mouseMoved, location: CGPoint(x: windowSize.width / 2 + x, y: windowSize.height - y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0
        ))
        let screen = try XCTUnwrap(NSScreen.main).frame
        pointer = CGPoint(x: screen.midX + x, y: screen.maxY - y)
        host.mouseMoved(with: event)
    }

    /// The real pointer is elsewhere, and whenever the system notices that SwiftUI
    /// takes it for gone. So it comes in again before every place.
    private func movePointerIn(_ x: CGFloat, _ y: CGFloat) throws {
        try enter()
        try movePointer(x, y)
    }

    private func movePointerAway() throws { try movePointer(0, windowSize.height - 1) }

    /// Whether resting there opens the notch. Leaves it closed.
    private func opens(_ x: CGFloat, _ y: CGFloat, settled: Bool = true) async throws -> Bool {
        try movePointerIn(x, y)
        for _ in 0..<8 where model.notchState == .closed { try await wait(25) }
        let isOpen = model.notchState == .open
        try movePointerAway()
        if isOpen { model.close() }
        try await wait(isOpen && settled ? 700 : 20)
        return isOpen
    }

    private func sweep(_ name: String, y: CGFloat = 6) async throws -> [Int] {
        var open: [Int] = []
        for x in stride(from: -320, through: 320, by: 20) where try await opens(CGFloat(x), y) { open.append(x) }
        print("BARRIDO \(name) y=\(Int(y)) mitad=\(model.closedNotchSize.width / 2) abre en \(open)")
        return open
    }

    func testClosedOnlyOpensOnTheShape() async throws {
        let half = AgentPillMetrics(closedNotchWidth: model.closedNotchSize.width).totalWidth / 2
        let top = try await sweep("cerrado")
        XCTAssertTrue(top.contains(0))
        XCTAssertTrue(top.allSatisfy { abs(CGFloat($0)) <= half + 4 }, "\(top)")
        for y in [50, 100, 180] as [CGFloat] {
            let below = try await sweep("cerrado", y: y)
            XCTAssertEqual(below, [])
        }
    }

    func testRightAfterClosing() async throws {
        let half = AgentPillMetrics(closedNotchWidth: model.closedNotchSize.width).totalWidth / 2
        for delay in [0, 150, 400] {
            for (x, y) in [(-280, 10), (280, 10), (-200, 60), (200, 60), (0, 120), (-170, 10), (170, 10)] as [(CGFloat, CGFloat)] {
                XCTAssertTrue(model.open())
                try await wait(500)
                model.close()
                try await wait(delay)
                let isOpen = try await opens(x, y, settled: false)
                print("BARRIDO tras cerrar \(delay) ms (\(Int(x)),\(Int(y))) \(isOpen)")
                XCTAssertFalse(isOpen, "\(delay) ms at \(x), \(y); half \(half)")
            }
        }
    }

    func testNotice() async throws {
        AgentActivityFeedMonitor.shared.apply([.activity(AgentActivity(
            id: "b", source: "claude-code", project: "api", state: .done, updatedAt: .now
        ))])
        for _ in 0..<20 where AgentActivityFeedMonitor.shared.notice == nil { try await wait(50) }
        try await wait(500)
        var open: [CGFloat] = []
        for x in [-280, -220, 220, 280] as [CGFloat] where try await opens(x, 10) { open.append(x) }
        print("BARRIDO aviso abre en \(open)")
        XCTAssertEqual(open, [])
        // Gone again.
        AgentActivityFeedMonitor.shared.dismissNotice()
        try await wait(600)
        for x in [-180, -160, 160, 180] as [CGFloat] where try await opens(x, 45) { open.append(x) }
        XCTAssertEqual(open, [])
    }

    func testWithATimerItOnlyOpensOnTheShape() async throws {
        set(.countdownSound, false)
        AgentActivityFeedMonitor.shared.apply([])
        let center = CountdownCenter.shared
        center.cancelAll()
        restore.append { center.cancelAll() }
        center.add(.timer, end: .now + 600)
        try await wait(700)
        let edge = AgentPillMetrics(closedNotchWidth: model.closedNotchSize.width).totalWidth / 2
        for x in [edge + 14, edge + 40, -edge - 14] {
            let isOpen = try await opens(x, 14)
            XCTAssertFalse(isOpen, "\(x)")
        }
        let isOpen = try await opens(0, 14)
        XCTAssertTrue(isOpen)
    }

    /// From the panel over the gap to the bar, and away.
    func testThePointerGoesToTheBarWithoutClosing() async throws {
        let bar = openNotchSize.height + SectionBarMetrics.gap + SectionBarMetrics.height / 2
        let isOpenThere = try await opens(0, bar)
        XCTAssertFalse(isOpenThere, "there is no bar while it is closed")
        // SwiftUI now and then misses the first of these.
        for _ in 0..<4 where model.notchState == .closed {
            try movePointerIn(0, 10)
            for _ in 0..<20 where model.notchState == .closed { try await wait(25) }
            if model.notchState == .closed { try movePointerAway(); try await wait(100) }
        }
        XCTAssertEqual(model.notchState, .open)
        try await wait(600)
        for y in [100, 176, openNotchSize.height + SectionBarMetrics.gap / 2, bar] as [CGFloat] {
            try movePointerIn(0, y)
            // Longer than it waits before it closes.
            try await wait(600)
            XCTAssertEqual(model.notchState, .open, "\(y)")
        }
        try movePointer(SectionBarMetrics.size(buttons: 9).width / 2 + 30, bar)
        for _ in 0..<40 where model.notchState == .open { try await wait(50) }
        XCTAssertEqual(model.notchState, .closed, "beside the bar is outside")
        try await wait(700)
        let opensAgain = try await opens(0, bar)
        XCTAssertFalse(opensAgain)
    }

    /// While it opens and folds, what reacts is what is drawn.
    func testDuringTheAnimation() async throws {
        XCTAssertTrue(model.open())
        try await wait(500)
        try movePointer(250, 100)
        model.close()
        try await wait(900)
        for step in 1...6 {
            try movePointer(250 + CGFloat(step), 100)
            try await wait(30)
        }
        XCTAssertEqual(model.notchState, .closed, "the pointer was on the open notch, not on the closed one")
        // It still opens when one goes there.
        let isOpen = try await opens(0, 10)
        XCTAssertTrue(isOpen)
    }

    /// Two fingers down.
    private func scroll(_ x: CGFloat, _ y: CGFloat) async throws {
        try movePointer(x, y)
        for _ in 0..<12 {
            let source = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 60, wheel2: 0, wheel3: 0))
            // The window it belongs to.
            for field in [51, 91, 92] as [UInt32] {
                if let field = CGEventField(rawValue: field) { source.setIntegerValueField(field, value: Int64(window.windowNumber)) }
            }
            let event = try XCTUnwrap(NSEvent(cgEvent: source))
            XCTAssertIdentical(event.window, window)
            NSApp.sendEvent(event)
            try await wait(10)
        }
        try await wait(400)
    }

    func testScrollingOnlyOpensOnTheNotch() async throws {
        set(.openNotchOnHover, false)
        set(.enableGestures, true)
        set(.normalizeGestureDirection, false)
        for (x, y) in [(-280, 10), (280, 10), (-200, 60), (0, 120)] as [(CGFloat, CGFloat)] {
            try await scroll(x, y)
            XCTAssertEqual(model.notchState, .closed, "\(x), \(y)")
            if model.notchState == .open {
                model.close()
                try await wait(700)
            }
        }
        try await scroll(0, 10)
        XCTAssertEqual(model.notchState, .open)
    }

    /// On its way to the menu bar.
    func testCrossingQuicklyDoesNotOpen() async throws {
        for _ in 0..<5 {
            for x in stride(from: -300, through: 300, by: 30) as StrideThrough<CGFloat> {
                try movePointer(x, 8)
                try await wait(8)
            }
            try movePointerAway()
            try await wait(150)
            XCTAssertEqual(model.notchState, .closed)
            if model.notchState == .open {
                model.close()
                try await wait(700)
            }
        }
    }
}
