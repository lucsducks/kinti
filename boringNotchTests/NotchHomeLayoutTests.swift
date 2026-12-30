//
//  NotchHomeLayoutTests.swift
//  boringNotchTests
//
//  How large the sections are, what is in the bar below them, and what Home says.
//

import Defaults
import XCTest

@testable import boringNotch

final class NotchHomeLayoutTests: XCTestCase {
    private static let notches: [CGFloat] = [185, 189, 204, 224, 260]
    private static let sections: [NotchViews] = [.home, .agents, .today, .shelf, .notes, .timer, .stats]

    // MARK: - Sizes

    func testAllSectionsAreAsTallAndAsWideAsTheyNeed() {
        for section in Self.sections {
            let size = NotchSizing.openSize(section, closedNotchWidth: 189)
            XCTAssertEqual(size.height, 178, "the bar must not move")
            let visible = size.width - 2 * cornerRadiusInsets.opened.top
            XCTAssertTrue((379...421).contains(visible), "\(section) \(visible)")
        }
        XCTAssertEqual(NotchSizing.visibleWidth(.home, closedNotchWidth: 189), 420)
        XCTAssertEqual(NotchSizing.visibleWidth(.today, closedNotchWidth: 189), 380, accuracy: 1)
    }

    func testThreeNotesFitBelowTheFieldWithRoomToSpare() {
        let used = NotesTabView.fieldHeight + 2 * NotesTabView.fieldMargin + 3 * NoteRow.height
        let left = NotchSizing.contentHeight(closedHeight: 33) + NotchSizing.bottomPadding - used
        XCTAssertTrue((12..<20).contains(left), "\(left)")
        XCTAssertEqual(CountdownRow.height, NoteRow.height)
    }

    func testTheNameAndTheActionFitBesideEveryNotch() {
        for notch in Self.notches {
            for section in Self.sections {
                let content = NotchSizing.contentWidth(section, closedNotchWidth: notch)
                XCTAssertGreaterThanOrEqual((content - (notch - 4)) / 2, NotchSizing.headerSideWidth - 0.5, "\(section) \(notch)")
                XCTAssertLessThanOrEqual(NotchSizing.openSize(section, closedNotchWidth: notch).width, windowSize.width - 2 * openNotchSideRoom)
            }
        }
        for height: CGFloat in [0, 15, 24, 33, 38, 43] {
            XCTAssertGreaterThanOrEqual(NotchSizing.contentHeight(closedHeight: height), 127)
        }
    }

    // MARK: - Bar

    private func tabs(all: Bool = true, notes: Bool = true) -> [TabModel] {
        visibleTabs(agentsEnabled: all, calendarEnabled: all, shelfEnabled: all, notesEnabled: notes, timersEnabled: true, statsEnabled: all)
    }

    func testTheBarHasTheSectionsAndSettings() {
        let items = SectionBarItem.items(tabs: tabs(), hasMicrophone: false, hasSettings: true)
        XCTAssertEqual(items.map(\.id), ["home", "agents", "today", "shelf", "notes", "stats"].map { "section-\($0)" } + ["settings"])
        XCTAssertEqual(SectionBarItem.items(tabs: [tabs()[0]], hasMicrophone: false, hasSettings: true).map(\.id), ["settings"],
                       "Home alone is no choice")
        XCTAssertEqual(SectionBarItem.items(tabs: [], hasMicrophone: true, hasSettings: false), [.microphone])
        XCTAssertEqual(SectionBarMetrics.size(buttons: 0), .zero)
        XCTAssertEqual(SectionBarMetrics.size(buttons: 6), CGSize(width: 6 * 38 + 5 * 2 + 8, height: 36))
        // Nine at most, and still narrower than the panel.
        XCTAssertLessThan(SectionBarMetrics.size(buttons: 9).width, 380)
        XCTAssertLessThanOrEqual(openNotchSize.height + SectionBarMetrics.reach, windowSize.height)
    }

    func testTimersHaveASectionOnlyWithoutNotes() {
        XCTAssertEqual(tabs(all: false).map(\.view), [.home, .notes])
        XCTAssertEqual(tabs(all: false, notes: false).map(\.view), [.home, .timer])
    }

    // MARK: - Home

    func testThePlayerStaysWhileThereIsASong() {
        XCTAssertTrue(NotchHomeView.showsPlayer(title: "Vuelo corto", hidesWhenClosed: true, isAppClosed: false))
        XCTAssertTrue(NotchHomeView.showsPlayer(title: "Vuelo corto", hidesWhenClosed: false, isAppClosed: true))
        XCTAssertFalse(NotchHomeView.showsPlayer(title: "Vuelo corto", hidesWhenClosed: true, isAppClosed: true))
        XCTAssertFalse(NotchHomeView.showsPlayer(title: "", hidesWhenClosed: false, isAppClosed: false))
    }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func agent(_ id: String, _ state: AgentActivityState = .waiting) -> AgentActivity {
        AgentActivity(id: id, source: "codex", project: id, state: state, updatedAt: now)
    }

    private func event(
        _ title: String, in minutes: Double, lasts: Double = 60, isAllDay: Bool = false, type: EventType = .event(.accepted)
    ) -> EventModel {
        let start = now + minutes * 60
        return EventModel(
            id: title, start: start, end: start + lasts * 60, title: title, location: nil, notes: nil, url: nil, isAllDay: isAllDay,
            type: type, calendar: CalendarModel(id: "c", account: "a", title: "Trabajo", color: .systemTeal, isSubscribed: false, isReminder: false),
            participants: [], timeZone: nil, hasRecurrenceRules: false, priority: nil, meetingLink: nil
        )
    }

    func testTheLineSaysWhatIsPendingOrIsNotThere() {
        XCTAssertTrue(HomePending(waiting: [], next: nil, now: now).isEmpty)
        let both = HomePending(waiting: [agent("tienda-web")], next: event("Reunión", in: 1), now: now)
        XCTAssertTrue(both.agents?.contains("tienda-web") == true)
        XCTAssertTrue(both.meeting?.hasPrefix("Reunión · ") == true)
        let several = HomePending(waiting: [agent("a"), agent("b")], next: nil, now: now)
        XCTAssertTrue(several.agents?.contains("2") == true)
        XCTAssertNil(several.meeting)
        XCTAssertTrue(HomePending(waiting: [], next: event("Mañana", in: 24 * 60), now: now).isEmpty, "tomorrow is not pending yet")
    }

    func testWhatIsNext() {
        let events = [
            event("terminó", in: -90), event("hace rato", in: -30), event("rechazada", in: 5, type: .event(.declined)),
            event("todo el día", in: 1, isAllDay: true), event("recordatorio", in: 2, type: .reminder(completed: false)),
            event("después", in: 90), event("pronto", in: 20),
        ]
        XCTAssertEqual(DayAgenda.next(in: events, at: now)?.title, "pronto")
        XCTAssertEqual(DayAgenda.next(in: events + [event("recién", in: -5)], at: now)?.title, "recién", "still worth joining")
        XCTAssertNil(DayAgenda.next(in: Array(events.prefix(5)), at: now))
        XCTAssertEqual(
            DayAgenda.order(events, at: now).map(\.title),
            ["hace rato", "rechazada", "recordatorio", "después", "pronto", "todo el día", "terminó"]
        )
    }

    // MARK: - Agents

    func testThreeAgentsAtMostAndTheWaitingOnesFirst() {
        let feed = AgentActivityFeed.boardActivities(
            from: (0..<4).map { agent("work\($0)", .running) } + [agent("wait", .waiting)], now: now
        )
        let rows = AgentShortList.rows(feed)
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows.first?.id, "wait")
        XCTAssertTrue(AgentShortList.hidesSomething(activities: 4, limits: 0, balances: 0))
        XCTAssertTrue(AgentShortList.hidesSomething(activities: 1, limits: 3, balances: 0))
        XCTAssertFalse(AgentShortList.hidesSomething(activities: 3, limits: 2, balances: 0))
    }

    func testTwoLimitsAtMostOneOfEachProvider() {
        func quota(_ source: String, _ label: String, _ used: Double) -> QuotaReading {
            QuotaReading(id: "\(source)-\(label)", source: source, label: label, usedPercent: used, resetsAt: nil, updatedAt: now)
        }
        let quotas = [quota("claude", "Session", 41), quota("claude", "Weekly", 64), quota("codex", "Weekly", 72), quota("gemini", "Daily", 12)]
        XCTAssertEqual(AgentShortList.limits(quotas, chosen: nil, now: now).map(\.id), ["claude-Weekly", "codex-Weekly"])
        XCTAssertEqual(AgentShortList.limits(quotas, chosen: quotas[3], now: now).map(\.id), ["codex-Weekly", "gemini-Daily"])
        XCTAssertEqual(AgentShortList.limits(quotas, chosen: quotas[0], now: now).map(\.id), ["claude-Session", "codex-Weekly"])
        XCTAssertEqual(AgentShortList.limits([], chosen: nil, now: now), [])
    }
}
