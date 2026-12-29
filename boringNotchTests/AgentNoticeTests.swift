//
//  AgentNoticeTests.swift
//  boringNotchTests
//
//  Each event is announced once: not again on the next reading, nor after a
//  restart. Also the order and the widths of what the notch shows.
//

import XCTest

@testable import boringNotch

final class AgentNoticeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func activity(
        _ id: String, _ state: AgentActivityState, ago: TimeInterval = 1, source: String = "claude-code", project: String? = nil
    ) -> AgentActivity {
        AgentActivity(id: id, source: source, project: project ?? id, state: state, updatedAt: now.addingTimeInterval(-ago))
    }

    private func quota(_ used: Double, id: String = "limits-codex-weekly") -> FeedItem {
        .quota(QuotaReading(id: id, source: "codex", label: "Weekly", usedPercent: used, resetsAt: nil, updatedAt: now))
    }

    private func approval(_ id: String, project: String = "shop", expiresIn: TimeInterval = 45) -> FeedItem {
        .approval(ApprovalRequest(
            id: id, source: "claude-code", project: project, summary: "Bash: npm test",
            expiresAt: now.addingTimeInterval(expiresIn), updatedAt: now
        ))
    }

    private func read(
        _ tracker: inout AgentEventTracker, _ items: [FeedItem], approvals: Bool = true, threshold: Double = 80, at date: Date? = nil
    ) -> [AgentEvent] {
        tracker.newEvents(in: items, approvalsEnabled: approvals, quotaThreshold: threshold, now: date ?? now)
    }

    // MARK: - Once per event

    func testNothingIsAnnouncedAfterARestart() {
        var tracker = AgentEventTracker()
        let items: [FeedItem] = [.activity(activity("a", .done)), .activity(activity("b", .waiting)), quota(90), approval("p")]
        XCTAssertEqual(read(&tracker, items), [])
        XCTAssertEqual(read(&tracker, items), [])
    }

    func testAnEventIsAnnouncedOnceHoweverOftenTheFilesAreRead() {
        var tracker = AgentEventTracker()
        XCTAssertEqual(read(&tracker, [.activity(activity("a", .running, ago: 30))]), [])
        let finished: [FeedItem] = [.activity(activity("a", .done))]
        XCTAssertEqual(read(&tracker, finished).map(\.kind), [.finished])
        XCTAssertEqual(read(&tracker, finished), [])
        XCTAssertEqual(read(&tracker, finished), [])
    }

    func testAFileThatGoesAwayForAMomentIsNotNews() {
        var tracker = AgentEventTracker()
        _ = read(&tracker, [])
        XCTAssertEqual(read(&tracker, [.activity(activity("a", .done))]).count, 1)
        XCTAssertEqual(read(&tracker, []), [])
        XCTAssertEqual(read(&tracker, [.activity(activity("a", .done))]), [])
    }

    func testEveryFinishedTurnIsAnEventButWaitingAgainIsNot() {
        var tracker = AgentEventTracker()
        _ = read(&tracker, [.activity(activity("codex", .done, ago: 60)), .activity(activity("claude", .waiting, ago: 60))])
        let events = read(&tracker, [.activity(activity("codex", .done, ago: 2)), .activity(activity("claude", .waiting, ago: 2))])
        XCTAssertEqual(events.map(\.recordID), ["codex"])
    }

    func testOldRecordsAndWorkingAgentsAreNotNews() {
        var tracker = AgentEventTracker()
        _ = read(&tracker, [])
        XCTAssertEqual(read(&tracker, [.activity(activity("a", .done, ago: 600)), .activity(activity("b", .running))]), [])
    }

    func testALimitIsAnnouncedWhenItReachesTheThreshold() {
        var tracker = AgentEventTracker()
        _ = read(&tracker, [quota(70)])
        XCTAssertEqual(read(&tracker, [quota(81)]).map(\.kind), [.limit])
        XCTAssertEqual(read(&tracker, [quota(86)]), [])
        XCTAssertEqual(read(&tracker, [quota(79)]), [])
        XCTAssertEqual(read(&tracker, [quota(81)]), [], "it only wavers around the threshold")
        XCTAssertEqual(read(&tracker, [quota(3)]), [])
        XCTAssertEqual(read(&tracker, [quota(80)]).count, 1, "a new period")
        XCTAssertEqual(read(&tracker, [quota(100, id: "other")], threshold: 101), [], "warnings are off")
    }

    func testPermissionsFollowTheirSetting() {
        var tracker = AgentEventTracker()
        _ = read(&tracker, [])
        XCTAssertEqual(read(&tracker, [approval("p")], approvals: false), [])
        XCTAssertEqual(read(&tracker, [approval("p")]), [], "turning it on is not an event")
        XCTAssertEqual(read(&tracker, [approval("p"), approval("q"), approval("late", expiresIn: -1)]).map(\.recordID), ["q"])
    }

    // MARK: - Grouping

    func testEventsAreGroupedMostUrgentFirst() {
        var tracker = AgentEventTracker()
        _ = read(&tracker, [quota(10)])
        let events = read(&tracker, [
            .activity(activity("done", .done)), .activity(activity("error", .error)),
            .activity(activity("waiting", .waiting)), quota(95), approval("p")
        ])
        XCTAssertEqual(events.map(\.kind), [.permission, .waiting, .failed, .limit, .finished])
    }

    func testAPermissionReplacesTheWaitingItCauses() {
        var tracker = AgentEventTracker()
        _ = read(&tracker, [])
        let events = read(&tracker, [.activity(activity("a", .waiting, project: "shop")), approval("p", project: "shop")])
        XCTAssertEqual(events.map(\.kind), [.permission])
    }

    func testLaterEventsJoinTheNoticeOnScreen() throws {
        let first = AgentEvent(kind: .finished, recordID: "a", source: "codex", project: "one")
        let second = AgentEvent(kind: .finished, recordID: "b", source: "claude", project: "one")
        let notice = try XCTUnwrap(AgentNotice(events: [first])?.adding([second]))
        XCTAssertEqual(notice.sharedKind, .finished)
        XCTAssertEqual(notice.projects, ["one"])
        XCTAssertEqual(notice.adding([second])?.events.count, 2)

        let waits = AgentEvent(kind: .waiting, recordID: "a", source: "codex", project: "one")
        XCTAssertEqual(notice.adding([waits])?.events, [waits, second], "only the latest state of an agent counts")
        XCTAssertNil(AgentNotice(events: []))
    }

    @MainActor
    func testTheMonitorHoldsBackOnlyWhatIsOff() {
        let monitor = AgentActivityFeedMonitor.shared
        monitor.apply([], now: now)
        monitor.apply([.activity(activity("monitor", .running))], now: now)
        XCTAssertEqual(monitor.board.activities.map(\.id), ["monitor"])
        XCTAssertEqual(monitor.attentionActivities, [], "working agents do not take the closed notch")
        monitor.apply([], now: now)
        monitor.dismissNotice()
    }

    // MARK: - Lists

    func testTheOpenListHasWorkingAgentsAndStartsWithThoseWaiting() {
        let listed = AgentActivityFeed.boardActivities(from: [
            activity("done", .done, ago: 300), activity("working", .running, ago: 60),
            activity("waiting", .waiting, ago: 900), activity("old", .done, ago: 4_000),
            activity("stuck", .running, ago: 7 * 3_600)
        ], now: now)
        XCTAssertEqual(listed.map(\.id), ["waiting", "working", "done"])
    }

    func testSeveralWaitingAgentsShareOnePill() {
        let one = activity("a", .waiting), two = activity("b", .waiting), done = activity("c", .done)
        XCTAssertEqual(LiveActivityItem.agents([one, done]), [.agent(one), .agent(done)])
        XCTAssertEqual(LiveActivityItem.agents([one, two, done]), [.waitingAgents([one, two]), .agent(done)])
        XCTAssertEqual(LiveActivityItem.agents([one, two, done]).first?.agentPill?.badge, .count(2))
        XCTAssertEqual(LiveActivityItem.agents((0..<9).map { activity("\($0)", .done) }).count, 3)
    }

    // MARK: - Widths

    func testThePillReachesAsFarOnBothSides() {
        let metrics = AgentPillMetrics(closedNotchWidth: 189)
        XCTAssertEqual(metrics.totalWidth, 257)
        XCTAssertEqual(metrics.gapWidth, 185, "nothing is drawn behind the hardware's notch")
        XCTAssertEqual(AgentPillMetrics(closedNotchWidth: 189, minimumWidth: 300).totalWidth, 300)
    }

    func testThePillFitsEveryDisplay() {
        // Widths `getClosedNotchSize` gives: 185 without a hardware notch, otherwise
        // the notch plus 4 points, wider on scaled displays.
        for width: CGFloat in [185, 189, 204, 224, 260] {
            let metrics = AgentPillMetrics(closedNotchWidth: width)
            XCTAssertEqual(metrics.totalWidth, width - 4 + 72)
            XCTAssertEqual(metrics.gapWidth + 2 * metrics.slotWidth + 2 * AgentPillMetrics.edgePadding, metrics.totalWidth)
            XCTAssertLessThan(metrics.totalWidth, windowSize.width)
        }
        // Custom, external, Intel and notched menu bar heights.
        for height: CGFloat in [15, 22, 24, 29, 32, 33, 37, 38, 43] {
            let size = AgentPillMetrics.iconSize(notchHeight: height)
            XCTAssertGreaterThanOrEqual(size, 9)
            XCTAssertLessThanOrEqual(size, min(15, height))
        }
    }

    func testANoticeIsNeverNarrowerThanThePillNorTooWide() throws {
        func width(_ project: String, pill: CGFloat = 257) throws -> CGFloat {
            let event = AgentEvent(kind: .finished, recordID: "a", source: "claude", project: project)
            return AgentNoticeMetrics.width(for: AgentNoticeText(try XCTUnwrap(AgentNotice(events: [event]))), pillWidth: pill)
        }
        XCTAssertEqual(try width("a"), AgentNoticeMetrics.minimumWidth)
        XCTAssertEqual(try width(String(repeating: "wide", count: 20)), AgentNoticeMetrics.maximumWidth)
        XCTAssertEqual(try width("a", pill: 330), 330)
    }
}
