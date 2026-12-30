//
//  ContourTests.swift
//  boringNotchTests
//
//  What takes the closed notch, whose turn it is under it, and the light
//  along its edge.
//

import AppKit
import Combine
import Defaults
import XCTest

@testable import boringNotch

@MainActor
final class ContourTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func agent(_ id: String, _ state: AgentActivityState) -> AgentActivity {
        AgentActivity(id: id, source: "codex", project: id, state: state, updatedAt: now)
    }

    private func meeting(in minutes: Double) throws -> MeetingNotice {
        let link = MeetingLink(url: try XCTUnwrap(URL(string: "https://meet.google.com/abc-defg-hij")), provider: .googleMeet)
        return MeetingNotice(EventModel(
            id: "m", start: now + minutes * 60, end: now + minutes * 60 + 1_800, title: "Reunión", location: nil, notes: nil, url: nil,
            isAllDay: false, type: .event(.accepted),
            calendar: CalendarModel(id: "c", account: "a", title: "Trabajo", color: .systemTeal, isSubscribed: false, isReminder: false),
            participants: [], timeZone: nil, hasRecurrenceRules: false, priority: nil, meetingLink: link
        ), link: link)
    }

    // MARK: - One activity

    func testOnlyTheMostUrgentIsShown() throws {
        let request = ApprovalRequest(id: "p", source: "codex", project: "web", summary: "ls", expiresAt: now + 60, updatedAt: now)
        let waiting = [agent("a", .waiting)], working = [agent("b", .running)]
        let soon = try meeting(in: 5), timer = Countdown(kind: .timer, end: now + 600, now: now)
        func first(_ skipped: Int) -> String? {
            ClosedActivity.first(
                approvals: skipped < 1 ? [request] : [], waiting: skipped < 2 ? waiting : [], meeting: skipped < 3 ? soon : nil,
                countdown: skipped < 4 ? timer : nil, working: skipped < 5 ? working : [], hasMusic: skipped < 6
            )?.id
        }
        XCTAssertEqual(
            (0...6).map(first),
            ["approval-p", "waiting", "meeting-\(soon.id)", "countdown-\(timer.id)", "working", "music", nil]
        )
    }

    func testTheMonitorSaysWhoWorksAndWhoWaits() {
        let monitor = AgentActivityFeedMonitor.shared
        defer { monitor.apply([]); monitor.dismissNotice() }
        monitor.apply([.activity(agent("a", .waiting)), .activity(agent("b", .running)), .activity(agent("c", .done))], now: now)
        XCTAssertEqual(monitor.attentionActivities.map(\.id), ["a"])
        XCTAssertEqual(monitor.workingActivities.map(\.id), ["b"], "whoever is done takes no place")
    }

    // MARK: - Queue

    private func wait(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }

    func testNoticesComeOneAfterTheOther() async {
        let queue = NoticeQueue(gap: .milliseconds(40), look: .milliseconds(10))
        var over: [ClosedNotice] = [], seen: [ClosedNotice?] = []
        let watch = queue.$current.dropFirst().sink { seen.append($0) }
        for notice in [ClosedNotice.song, .app, .agents] {
            queue.add(notice, for: .milliseconds(120)) { over.append(notice) }
        }
        XCTAssertEqual(queue.current, .song, "the first one does not wait")
        XCTAssertEqual(queue.waiting, [.agents, .app], "the most urgent is next")
        await wait(900)
        XCTAssertNil(queue.current)
        XCTAssertEqual(over, [.song, .agents, .app])
        XCTAssertEqual(seen, [.song, nil, .agents, nil, .app, nil], "never two at once")
        watch.cancel()
    }

    func testTheSameKindSharesOneTurn() async {
        let queue = NoticeQueue(gap: .milliseconds(20), look: .milliseconds(10))
        var over = 0
        queue.add(.app, for: .milliseconds(200)) { over += 1 }
        queue.add(.app, for: .milliseconds(200)) { over += 1 }
        XCTAssertEqual(queue.waiting, [])
        await wait(120)
        // One more keeps it there a little longer.
        queue.add(.app, for: .milliseconds(300)) { over += 1 }
        await wait(150)
        XCTAssertEqual(queue.current, .app)
        await wait(350)
        XCTAssertNil(queue.current)
        XCTAssertEqual(over, 1)
    }

    func testItWaitsForWhatHasThePlace() async {
        var isBlocked = true
        let queue = NoticeQueue(gap: .milliseconds(10), look: .milliseconds(10)) { isBlocked }
        queue.add(.agents, for: .milliseconds(200))
        await wait(80)
        XCTAssertNil(queue.current)
        isBlocked = false
        await wait(80)
        XCTAssertEqual(queue.current, .agents)
        queue.remove(.agents)
        XCTAssertNil(queue.current)
    }

    func testRemovingOneLetsTheNextIn() async {
        let queue = NoticeQueue(gap: .milliseconds(10), look: .milliseconds(10))
        queue.add(.agents, for: .seconds(30))
        queue.add(.headphones, for: .milliseconds(300))
        queue.remove(.agents)
        await wait(120)
        XCTAssertEqual(queue.current, .headphones)
        queue.add(.power, for: .seconds(1))
        queue.remove(.power)
        await wait(400)
        XCTAssertNil(queue.current)
    }

    // MARK: - Light

    func testProgressIsReadAtAnyMoment() {
        let song = ContourProgress.song(elapsed: 50, duration: 200, at: now, rate: 1)
        XCTAssertEqual(song.value(at: now), 0.25)
        XCTAssertEqual(song.value(at: now + 50), 0.5)
        XCTAssertEqual(song.value(at: now + 1_000), 1)
        XCTAssertEqual(ContourProgress.song(elapsed: 50, duration: 200, at: now, rate: 0).value(at: now + 50), 0.25, "paused")
        XCTAssertEqual(ContourProgress.song(elapsed: 50, duration: 0, at: now, rate: 1).value(at: now), 0)

        let timer = ContourProgress.countdown(Countdown(kind: .timer, end: now + 600, now: now))
        XCTAssertEqual(timer.value(at: now), 1, accuracy: 0.001)
        XCTAssertEqual(timer.value(at: now + 450), 0.25, accuracy: 0.001)
        XCTAssertEqual(timer.value(at: now + 700), 0)

        let approach = ContourProgress.approach(to: now + 300, over: 600)
        XCTAssertEqual(approach.value(at: now), 0.5, accuracy: 0.001)
        XCTAssertEqual(approach.value(at: now + 300), 1, accuracy: 0.001)
        XCTAssertEqual(approach.value(at: now - 900), 0)
    }

    func testProgressIsDrawnOncePerSecondAtMost() throws {
        for (duration, length) in [(30.0, 340.0), (212, 340), (3_600, 340), (36_000, 340)] {
            let progress = ContourProgress.song(elapsed: 0, duration: duration, at: now, rate: 1)
            let interval = try XCTUnwrap(progress.interval(length: length))
            XCTAssertGreaterThanOrEqual(interval, 1)
            XCTAssertLessThanOrEqual(interval, 30)
        }
        XCTAssertNil(ContourProgress(base: 0.3).interval(length: 340), "nothing moves, nothing runs")
    }

    func testWhenTheLightMayMove() {
        typealias Conditions = MotionBudget.Conditions
        XCTAssertEqual(Conditions().level, .full)
        XCTAssertEqual(Conditions(reducesMotion: true).level, .still)
        XCTAssertEqual(Conditions(isLowPower: true).level, .still)
        XCTAssertEqual(Conditions(battery: 15, isPluggedIn: false).level, .still)
        XCTAssertEqual(Conditions(battery: 15, isPluggedIn: true).level, .full)
        XCTAssertEqual(Conditions(battery: 60, isPluggedIn: false).level, .full)
        XCTAssertEqual(Conditions(isLocked: true).level, .paused)
        XCTAssertEqual(Conditions(reducesMotion: true, isDisplayAsleep: true).level, .paused)
    }

    func testTheLightRestsWhenNobodyLooksOrLessMotionIsWanted() throws {
        let budget = MotionBudget.shared
        budget.replace(.init())
        defer { budget.replace(.init()) }
        let isCovered = ContourView.isCovered
        ContourView.isCovered = { _ in false }
        defer { ContourView.isCovered = isCovered }
        let window = NSWindow(contentRect: CGRect(x: -4_000, y: 0, width: 600, height: 60), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = ContourView(frame: CGRect(x: 0, y: 0, width: 600, height: 60))
        window.contentView = view
        // Core Animation only runs what is on a display list.
        window.orderFrontRegardless()
        defer { window.close() }
        let path = ContourLine.path(NotchShape(topCornerRadius: 6, bottomCornerRadius: 14), in: CGRect(x: 163, y: 0, width: 274, height: 33))
        func show(_ style: ContourStyle) { view.show(style, along: path, length: 340, isThick: false) }
        func rest() { RunLoop.main.run(until: .now + 0.05) }

        for style in [ContourStyle.working, .waiting] {
            budget.replace(.init())
            rest()
            show(style)
            XCTAssertTrue(view.isAnimating)
            XCTAssertFalse(view.isFollowing, "Core Animation does it alone")
            for conditions in [MotionBudget.Conditions(reducesMotion: true), .init(isLowPower: true), .init(isLocked: true), .init(isDisplayAsleep: true)] {
                budget.replace(conditions)
                rest()
                XCTAssertFalse(view.isAnimating)
                XCTAssertEqual(view.shownShare, 1, "still there")
                budget.replace(.init())
                rest()
                XCTAssertTrue(view.isAnimating)
            }
        }

        show(ContourStyle(light: .progress(.song(elapsed: 50, duration: 200, at: .now, rate: 1)), colors: [.white]))
        XCTAssertFalse(view.isAnimating)
        XCTAssertTrue(view.isFollowing)
        XCTAssertEqual(view.shownShare, 0.25, accuracy: 0.01)
        budget.replace(.init(isLocked: true))
        rest()
        XCTAssertFalse(view.isFollowing)
        show(ContourStyle(light: .progress(ContourProgress(base: 0.4)), colors: [.white, .red]))
        XCTAssertFalse(view.isFollowing)
        window.contentView = nil
        XCTAssertFalse(view.isAnimating)
    }

    func testTheEdgeStaysInsideTheShape() {
        let rect = CGRect(x: 163, y: 0, width: 274, height: 33)
        let box = ContourLine.path(NotchShape(topCornerRadius: 6, bottomCornerRadius: 14), in: rect).boundingBoxOfPath
        XCTAssertTrue(rect.contains(box))
        XCTAssertEqual(box.maxY, 32, accuracy: 0.01)
        XCTAssertEqual(box.midX, rect.midX, accuracy: 0.01)
    }

    func testTheColorsOfACoverAreSeenOnBlack() async throws {
        func cover(_ left: NSColor, _ right: NSColor) -> NSImage {
            NSImage(size: CGSize(width: 100, height: 100), flipped: false) { rect in
                left.setFill()
                CGRect(x: 0, y: 0, width: 50, height: 100).fill()
                right.setFill()
                CGRect(x: 50, y: 0, width: 50, height: 100).fill()
                return rect.width > 0
            }
        }
        let colors = await cover(NSColor(srgbRed: 0.3, green: 0, blue: 0, alpha: 1), NSColor(srgbRed: 0, green: 0, blue: 0.35, alpha: 1)).contourColors()
        XCTAssertEqual(colors.count, 2)
        for color in colors { XCTAssertGreaterThan(color.brightnessComponent, 0.9) }
        XCTAssertGreaterThan(colors[0].redComponent, colors[0].blueComponent)
        XCTAssertGreaterThan(colors[1].blueComponent, colors[1].redComponent)
        let grey = await cover(.darkGray, .black).contourColors()
        XCTAssertEqual(grey, [.white])
    }

    // MARK: - Preferences

    /// The new design comes with other defaults. Whoever chose keeps the choice.
    func testNewDefaultsLeaveChoicesAlone() throws {
        for (key, expected) in [
            (Defaults.Keys.showBatteryIndicator, false), (.systemStatsEnabled, false), (.enableSneakPeek, true),
            (.playerColorTinting, false), (.lightingEffect, false), (.showMediaSourceAppIcon, false),
        ] {
            XCTAssertEqual(key.defaultValue, expected, key.name)
            let stored = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?[key.name]
            defer { if let stored { UserDefaults.standard.set(stored, forKey: key.name) } else { UserDefaults.standard.removeObject(forKey: key.name) } }
            for chosen in [true, false] {
                UserDefaults.standard.set(chosen, forKey: key.name)
                XCTAssertEqual(Defaults[key], chosen, key.name)
            }
        }
    }
}
