//
//  CountdownTests.swift
//  boringNotchTests
//
//  Timers and alarms with a clock that is set by hand.
//

import Defaults
import XCTest

@testable import boringNotch

@MainActor
final class CountdownTests: XCTestCase {
    private final class Sound: CountdownSound {
        var played: [Bool] = []
        var stops = 0
        func play(repeating: Bool) { played.append(repeating) }
        func stop() { stops += 1 }
    }

    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
    }

    private let clock = Clock()
    private let sound = Sound()
    private var folder = URL(fileURLWithPath: "/")
    private var url: URL { folder.appendingPathComponent("countdowns.json") }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        Defaults[.timersEnabled] = true
        Defaults[.countdownSound] = true
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
        Defaults.reset(.timersEnabled, .countdownSound)
    }

    private func makeCenter() -> CountdownCenter {
        let clock = clock
        return CountdownCenter(file: JSONFile(url: url), sound: sound, now: { clock.now })
    }

    func testRingsAtTheEndAndStops() throws {
        let center = makeCenter()
        center.startTimer(minutes: 5)
        XCTAssertTrue(center.isWaiting)
        clock.now += 299
        center.check()
        XCTAssertTrue(center.ringing.isEmpty)
        clock.now += 1
        center.check()
        let ringing = try XCTUnwrap(center.ringing.first)
        XCTAssertFalse(ringing.isLate)
        XCTAssertEqual(sound.played, [true])
        XCTAssertNil(center.present)
        XCTAssertFalse(center.isWaiting, "nothing is scheduled while there is nothing to wait for")
        center.check()
        XCTAssertEqual(sound.played, [true], "rings once")
        center.cancel(ringing.countdown.id)
        XCTAssertTrue(center.countdowns.isEmpty)
        XCTAssertTrue(center.ringing.isEmpty)
        XCTAssertGreaterThan(sound.stops, 0)
    }

    func testSurvivesARestart() {
        let first = makeCenter()
        first.startTimer(minutes: 25)
        first.add(.reminder, title: "Llamar", end: clock.now + 7_200)
        let saved = first.countdowns
        first.stop()

        clock.now += 600
        let second = makeCenter()
        second.start()
        XCTAssertEqual(second.countdowns, saved)
        XCTAssertEqual(second.countdowns[0].remaining(at: clock.now), 900, accuracy: 0.01)
        second.stop()
    }

    func testEndedWhileAsleepOrClosedTellsTheRealTime() throws {
        let first = makeCenter()
        let end = first.add(.alarm, end: clock.now + 1_800).end
        first.stop()
        clock.now += 1_800 + 720
        let second = makeCenter()
        second.start()
        let ringing = try XCTUnwrap(second.ringing.first)
        XCTAssertTrue(ringing.isLate)
        XCTAssertEqual(ringing.end, end)
        XCTAssertEqual(sound.played, [false], "told once, not alarmed")
        second.stop()
    }

    func testPauseKeepsWhatIsLeft() {
        let center = makeCenter()
        center.startTimer(minutes: 10)
        let id = center.countdowns[0].id
        clock.now += 60
        center.pause(id)
        XCTAssertFalse(center.isWaiting)
        clock.now += 10_000
        center.check()
        XCTAssertTrue(center.ringing.isEmpty)
        XCTAssertEqual(center.countdowns[0].remaining(at: clock.now), 540, accuracy: 0.01)
        XCTAssertEqual(center.present?.id, id)
        center.resume(id)
        XCTAssertEqual(center.countdowns[0].end, clock.now + 540)
    }

    func testAlarmsCannotBePaused() {
        let center = makeCenter()
        let alarm = center.add(.alarm, end: clock.now + 600)
        center.pause(alarm.id)
        XCTAssertFalse(center.countdowns[0].isPaused)
    }

    func testSnoozeRingsAgain() {
        let center = makeCenter()
        let timer = center.add(.timer, end: clock.now + 60)
        clock.now += 90
        center.check()
        XCTAssertEqual(center.ringing.count, 1)
        center.snooze(timer.id)
        XCTAssertTrue(center.ringing.isEmpty)
        XCTAssertEqual(center.countdowns[0].end, clock.now + 300)
        clock.now += 300
        center.check()
        XCTAssertEqual(center.ringing.count, 1)
        XCTAssertEqual(sound.played.count, 2)
    }

    func testFarAlarmsStayOutOfTheClosedNotch() {
        let center = makeCenter()
        let alarm = center.add(.alarm, end: clock.now + 5 * 3_600)
        XCTAssertNil(center.present)
        clock.now += 4 * 3_600
        center.check()
        XCTAssertEqual(center.present, alarm)
        let timer = center.add(.timer, end: clock.now + 60)
        XCTAssertEqual(center.present, timer, "what ends first")
    }

    func testTurningThemOffCancelsAll() async throws {
        let center = makeCenter()
        center.start()
        center.startTimer(minutes: 5)
        Defaults[.timersEnabled] = false
        for _ in 0..<20 where !center.countdowns.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(center.countdowns.isEmpty)
        XCTAssertFalse(center.isWaiting)
        center.stop()
    }

    func testUnreadableFileIsKept() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        let center = makeCenter()
        center.start()
        center.startTimer(minutes: 1)
        center.stop()
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 2)
        let kept = try XCTUnwrap(files.first { $0.lastPathComponent.contains("unreadable") })
        XCTAssertEqual(try Data(contentsOf: kept), Data("not json".utf8))
    }

    func testClock() {
        XCTAssertEqual(Countdown.clock(0), "0:00")
        XCTAssertEqual(Countdown.clock(0.02), "0:00")
        XCTAssertEqual(Countdown.clock(59.4), "1:00")
        XCTAssertEqual(Countdown.clock(878), "14:38")
        XCTAssertEqual(Countdown.clock(3_600), "1:00:00")
        XCTAssertEqual(Countdown.clock(-4), "0:00")
    }

    func testTimeNamesTheDayWhenItIsNotToday() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23, minute: 50)))
        let short = { (date: Date) in date.formatted(date: .omitted, time: .shortened) }
        XCTAssertEqual(Countdown.time(now + 300, now: now, calendar: calendar), short(now + 300))
        let tomorrow = Countdown.time(now + 1_200, now: now, calendar: calendar)
        XCTAssertTrue(tomorrow.contains(short(now + 1_200)))
        XCTAssertNotEqual(tomorrow, short(now + 1_200))
    }

    func testCustomTimerSteps() {
        XCTAssertEqual(TimerPanel.step(1, by: -1), 1)
        XCTAssertEqual(TimerPanel.step(9, by: 1), 10)
        XCTAssertEqual(TimerPanel.step(10, by: 1), 15)
        XCTAssertEqual(TimerPanel.step(15, by: -1), 10)
        XCTAssertEqual(TimerPanel.step(10, by: -1), 9)
        XCTAssertEqual(TimerPanel.step(12, by: -1), 10)
        XCTAssertEqual(TimerPanel.step(180, by: 1), 180)
    }

    func testBubblePrefersTheCountdown() {
        let countdown = LiveActivityItem.countdown(Countdown(kind: .timer, end: .now + 60))
        XCTAssertEqual(NotchBubble.second(in: [.music, countdown], selected: 0), countdown)
        XCTAssertNil(NotchBubble.second(in: [countdown], selected: 0))
    }
}
