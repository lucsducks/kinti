//
//  AgentWakeGuardTests.swift
//  boringNotchTests
//
//  When the Mac is kept awake. Never takes a real power assertion.
//

import XCTest
@testable import boringNotch

@MainActor
final class AgentWakeGuardTests: XCTestCase {
    private final class FakeAssertion: SleepPreventing {
        var isHeld = false
        var starts = 0
        var works = true
        func begin(reason: String) -> Bool { starts += 1; isHeld = works; return works }
        func end() { isHeld = false }
    }

    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var assertion = FakeAssertion()
    private var power = PowerReading.plugged
    private var isEnabled = true

    private func makeGuard() -> AgentWakeGuard {
        AgentWakeGuard(assertion: assertion, power: { self.power }, settings: { (self.isEnabled, 20) })
    }

    private func agent(
        _ state: AgentActivityState = .running, source: String = "codex", minutes: Double = 1, alive: Double? = nil
    ) -> AgentActivity {
        AgentActivity(
            id: "a", source: source, project: "app", state: state, updatedAt: now.addingTimeInterval(-minutes * 60),
            aliveAt: alive.map { now.addingTimeInterval(-$0 * 60) }
        )
    }

    func testHoldsOnlyWhileAnAgentWorks() {
        let wakeGuard = makeGuard()
        for state in [AgentActivityState.waiting, .done, .error] {
            wakeGuard.update([agent(state)], now: now)
            XCTAssertFalse(assertion.isHeld, state.rawValue)
        }
        wakeGuard.update([agent(.done), agent()], now: now)
        wakeGuard.update([agent()], now: now)
        XCTAssertTrue(assertion.isHeld && wakeGuard.isKeepingAwake)
        XCTAssertEqual(assertion.starts, 1)
        wakeGuard.update([agent(.done)], now: now)
        XCTAssertFalse(assertion.isHeld || wakeGuard.isKeepingAwake)
    }

    func testOffMeansOff() {
        isEnabled = false
        let wakeGuard = makeGuard()
        wakeGuard.update([agent()], now: now)
        XCTAssertEqual(assertion.starts, 0)
        isEnabled = true
        wakeGuard.update([agent()], now: now)
        isEnabled = false
        wakeGuard.update([agent()], now: now)
        XCTAssertFalse(assertion.isHeld)
    }

    func testSilentAgentsAreLetGo() {
        let wakeGuard = makeGuard()
        wakeGuard.update([agent(minutes: 300, alive: 2)], now: now)
        XCTAssertTrue(assertion.isHeld, "five hours in, but alive")
        wakeGuard.update([agent(minutes: 300, alive: 31)], now: now)
        XCTAssertFalse(assertion.isHeld)
        wakeGuard.update([agent(minutes: 31)], now: now)
        XCTAssertFalse(assertion.isHeld)
        wakeGuard.update([agent(minutes: -5)], now: now)
        XCTAssertFalse(assertion.isHeld, "a date in the future proves nothing")
    }

    func testRemoteChecksDoNotCount() {
        makeGuard().update([agent(source: "github"), agent(source: "gitlab")], now: now)
        XCTAssertEqual(assertion.starts, 0)
    }

    func testLowBattery() {
        let wakeGuard = makeGuard()
        power = PowerReading(isOnBattery: true, batteryLevel: 20)
        wakeGuard.update([agent()], now: now)
        XCTAssertTrue(assertion.isHeld)
        power.batteryLevel = 19
        wakeGuard.update([agent()], now: now)
        XCTAssertFalse(assertion.isHeld)
        power.isOnBattery = false
        wakeGuard.update([agent()], now: now)
        XCTAssertTrue(assertion.isHeld, "low, but charging")
    }

    func testReleaseAndRefusal() {
        let wakeGuard = makeGuard()
        wakeGuard.update([agent()], now: now)
        wakeGuard.release()
        XCTAssertFalse(assertion.isHeld || wakeGuard.isKeepingAwake)
        assertion.works = false
        wakeGuard.update([agent()], now: now)
        XCTAssertFalse(wakeGuard.isKeepingAwake, "no cup when the system refused")
    }

    func testSignOfLifeIsRead() throws {
        let data = Data(#"{"source":"codex","project":"app","state":"running","updatedAt":1800000000,"aliveAt":1800000600}"#.utf8)
        let activity = try XCTUnwrap(AgentActivityFeed.parse(data, id: "x"))
        XCTAssertEqual(activity.updatedAt, now, "the list still tells since when")
        XCTAssertEqual(activity.lastSignOfLife, now.addingTimeInterval(600))
    }
}
