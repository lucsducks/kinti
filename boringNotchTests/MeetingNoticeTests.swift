//
//  MeetingNoticeTests.swift
//  boringNotchTests
//

import Defaults
import XCTest

@testable import boringNotch

@MainActor
final class MeetingNoticeTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var restore: [() -> Void] = []

    override func setUp() async throws {
        let announced = Defaults[.announcedMeetings], isOn = Defaults[.meetingNotices], lead = Defaults[.meetingNoticeLeadMinutes]
        restore = [{
            Defaults[.announcedMeetings] = announced
            Defaults[.meetingNotices] = isOn
            Defaults[.meetingNoticeLeadMinutes] = lead
        }]
        Defaults[.announcedMeetings] = [:]
        Defaults[.meetingNotices] = true
        Defaults[.meetingNoticeLeadMinutes] = 2
    }

    override func tearDown() async throws { restore.forEach { $0() } }

    private func event(
        _ id: String, in minutes: Double, link: String? = "https://meet.google.com/abc-defg-hij", allDay: Bool = false,
        type: EventType = .event(.accepted)
    ) -> EventModel {
        let start = now.addingTimeInterval(minutes * 60)
        return EventModel(
            id: id, start: start, end: start.addingTimeInterval(1_800), title: id, location: nil, notes: nil, url: nil,
            isAllDay: allDay, type: type,
            calendar: CalendarModel(id: "c", account: "a", title: "Work", color: .systemTeal, isSubscribed: false, isReminder: false),
            participants: [], timeZone: nil, hasRecurrenceRules: false, priority: nil,
            meetingLink: link.flatMap(URL.init).map { MeetingLink(url: $0, provider: .googleMeet) }
        )
    }

    private func plan(_ events: [EventModel], announced: Set<String> = []) -> MeetingNoticePlan {
        MeetingNoticePlan(events: events, lead: 120, announced: announced)
    }

    func testOnlyMeetingsThatCanBeJoinedAreAnnounced() {
        let events = [
            event("no link", in: 1, link: nil), event("all day", in: 1, allDay: true), event("declined", in: 1, type: .event(.declined)),
            event("reminder", in: 1, type: .reminder(completed: false)), event("maybe", in: 1, link: "https://zoom.us/j/1", type: .event(.maybe)),
            event("accepted", in: 1)
        ]
        XCTAssertEqual(Set(plan(events).due(at: now).map(\.title)), ["maybe", "accepted"])
    }

    func testTheWindowOpensBeforeTheStartAndClosesShortlyAfter() {
        XCTAssertEqual(plan([event("a", in: 2.1)]).due(at: now), [])
        XCTAssertEqual(plan([event("a", in: 2)]).due(at: now).count, 1)
        XCTAssertEqual(plan([event("a", in: -2)]).due(at: now).count, 1, "the Mac may have been asleep")
        XCTAssertEqual(plan([event("a", in: -3)]).due(at: now), [])
        XCTAssertEqual(plan([event("a", in: 2.5), event("b", in: 60)]).nextDate(after: now), now.addingTimeInterval(30))
        XCTAssertNil(plan([event("a", in: 1)]).nextDate(after: now))
    }

    func testEachMeetingIsAnnouncedOnce() {
        let first = event("a", in: 1)
        XCTAssertEqual(plan([first], announced: [MeetingNoticePlan.key(for: first)]).due(at: now), [])
        // The next occurrence shares the identifier, but not the time.
        XCTAssertEqual(plan([event("a", in: 2)], announced: [MeetingNoticePlan.key(for: first)]).due(at: now).count, 1)
        // The same call in a personal and a work calendar.
        let twice = plan([first, event("b", in: 1)])
        XCTAssertEqual(twice.due(at: now).count, 1)
        XCTAssertEqual(twice.dueKeys(at: now).count, 2)
    }

    func testARestartDoesNotRepeatIt() async {
        let events = [event("a", in: 1.5)]
        let date = now
        let first = MeetingNotifier(fetch: { _, _ in events }, now: { date })
        await first.refresh()
        XCTAssertEqual(first.current?.title, "a")
        first.dismiss()
        await first.refresh()
        XCTAssertNil(first.current)
        let afterRestart = MeetingNotifier(fetch: { _, _ in events }, now: { date })
        await afterRestart.refresh()
        XCTAssertNil(afterRestart.current)
        first.stop()
        afterRestart.stop()
    }

    /// Its line closes beside the notch from ten minutes before.
    func testItIsUpcomingWhileItIsClose() async {
        let date = now
        for (minutes, isClose) in [(12.0, false), (9.9, true), (0, true), (-0.9, true), (-2, false)] {
            let event = event("a", in: minutes)
            let notifier = MeetingNotifier(fetch: { _, _ in [event] }, now: { date })
            await notifier.refresh()
            XCTAssertEqual(notifier.upcoming != nil, isClose, "\(minutes)")
            notifier.stop()
            XCTAssertNil(notifier.upcoming)
        }
    }

    func testNothingIsReadWhileItIsOff() async {
        Defaults[.meetingNotices] = false
        var reads = 0
        let notifier = MeetingNotifier(fetch: { _, _ in reads += 1; return [] })
        await notifier.refresh()
        XCTAssertEqual(reads, 0)
        XCTAssertNil(notifier.nextLook)
    }

    func testTiming() throws {
        func text(_ minutes: Double) throws -> String { try XCTUnwrap(plan([event("a", in: 1)]).due(at: now).first).timing(now: now.addingTimeInterval(60 - minutes * 60)) }
        XCTAssertTrue(try text(2).contains("2"))
        XCTAssertTrue(try text(1.2).contains("2"), "never promises less time than there is")
        XCTAssertEqual(try text(0), String(localized: "starts now"))
        XCTAssertTrue(try text(-2).contains("2"))
    }
}
