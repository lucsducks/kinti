//
//  WhatToShowTests.swift
//  boringNotchTests
//
//  Preferences per provider, their order, and what the page lists.
//

import Defaults
import SwiftUI
import XCTest
@testable import boringNotch

final class WhatToShowTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func quota(_ source: String, _ used: Double, age: TimeInterval = 60) -> QuotaReading {
        QuotaReading(
            id: "limits-\(source)", source: source, label: "Weekly", usedPercent: used, resetsAt: nil,
            updatedAt: now.addingTimeInterval(-age)
        )
    }

    private func activity(_ source: String, _ state: AgentActivityState = .running) -> AgentActivity {
        AgentActivity(id: "\(source)-1", source: source, project: "app", state: state, updatedAt: now)
    }

    func testDefaultsAreWhatWasShownBefore() {
        let visibility = AgentVisibility()
        XCTAssertTrue(visibility.showsActivity(of: "claude-code"))
        XCTAssertTrue(visibility.showsActivity(of: "something-new"))
        XCTAssertTrue(visibility.showsLimit(of: "claude"))
        XCTAssertTrue(visibility.showsLimit(of: "codex"))
        XCTAssertFalse(visibility.showsLimit(of: "gemini"), "more is added by choice")
        XCTAssertTrue(visibility.notifies(about: "codex"))
    }

    func testUpdatingKeepsLimitsThatWereOnScreen() {
        let before = ["gemini": AgentProviderPreference(limit: false), "zai": AgentProviderPreference(activity: false)]
        let after = AgentVisibility(preferences: AgentVisibility.seeded(before, keeping: ["claude", "copilot", "gemini", "zai"]))
        XCTAssertTrue(after.showsLimit(of: "copilot"))
        XCTAssertFalse(after.showsLimit(of: "gemini"), "a choice is never overwritten")
        XCTAssertTrue(after.showsLimit(of: "zai"))
        XCTAssertFalse(after.showsActivity(of: "zai"))
        XCTAssertNil(after.preferences["claude"], "defaults are not stored")
    }

    func testAnAgentAndItsProviderShareOnePreference() {
        let visibility = AgentVisibility(preferences: ["claude": AgentProviderPreference(activity: false, notices: false)])
        XCTAssertFalse(visibility.showsActivity(of: "claude-code"))
        XCTAssertTrue(visibility.showsLimit(of: "claude"))
        XCTAssertFalse(visibility.notifies(about: "claude-code"))
    }

    func testNotices() {
        func event(_ kind: AgentEvent.Kind, _ source: String) -> AgentEvent {
            AgentEvent(kind: kind, recordID: "r", source: source, project: "app")
        }
        let quiet = AgentVisibility(preferences: ["claude": AgentProviderPreference(notices: false)])
        XCTAssertFalse(quiet.allows(event(.finished, "claude-code")))
        XCTAssertFalse(quiet.allows(event(.limit, "claude")))
        XCTAssertTrue(quiet.allows(event(.permission, "claude-code")), "someone waits for the answer")
        XCTAssertTrue(quiet.allows(event(.finished, "codex")))
        XCTAssertFalse(quiet.allows(event(.limit, "gemini")), "its limit is not shown")
        XCTAssertFalse(AgentVisibility(showsLimits: false).allows(event(.limit, "codex")))
    }

    func testOrder() {
        let quotas = [quota("codex", 90), quota("claude", 60), quota("gemini", 30)]
        XCTAssertEqual(AgentVisibility().sorted(quotas, by: \.source).map(\.source), ["codex", "claude", "gemini"])
        XCTAssertEqual(
            AgentVisibility(order: ["gemini", "claude"]).sorted(quotas, by: \.source).map(\.source), ["gemini", "claude", "codex"]
        )
        XCTAssertEqual(AgentProviderListing.order(["a", "b", "c"], moving: "c", by: -1), ["a", "c", "b"])
        XCTAssertEqual(AgentProviderListing.order(["a", "b"], moving: "a", by: -1), ["a", "b"])
    }

    func testHomeLimit() {
        let quotas = [quota("gemini", 99), quota("codex", 72), quota("claude", 60)]
        XCTAssertEqual(AgentVisibility().homeLimit(from: quotas)?.source, "codex", "the highest of the visible ones")
        XCTAssertEqual(AgentVisibility(pinnedLimit: "limits-claude").homeLimit(from: quotas)?.source, "claude")
        XCTAssertEqual(AgentVisibility(pinnedLimit: "gone").homeLimit(from: quotas)?.source, "codex")
        XCTAssertNil(AgentVisibility(showsLimits: false).homeLimit(from: quotas))
    }

    @MainActor
    func testMonitorAppliesThePreferences() {
        let monitor = AgentActivityFeedMonitor.shared
        defer { monitor.apply([]); monitor.dismissNotice() }
        let items: [FeedItem] = [
            .activity(activity("claude-code", .waiting)), .activity(activity("codex")),
            .quota(quota("codex", 85)), .quota(quota("gemini", 95)), .quota(quota("claude", 99, age: 3 * 86_400)),
        ]
        monitor.apply(items, now: now, visibility: AgentVisibility())
        XCTAssertEqual(monitor.quotas.map(\.source), ["claude", "codex"])
        XCTAssertEqual(monitor.homeQuota?.source, "codex", "an old number is not the one to look at")
        XCTAssertEqual(monitor.alertQuota?.source, "codex")
        XCTAssertEqual(monitor.board.reported.map(\.id), ["claude", "codex", "gemini"])

        let choice = AgentVisibility(preferences: [
            "claude": AgentProviderPreference(notices: false), "codex": AgentProviderPreference(activity: false, notices: false),
            "gemini": AgentProviderPreference(limit: true),
        ])
        monitor.apply(items, now: now, visibility: choice)
        XCTAssertEqual(monitor.board.activities.map(\.source), ["claude-code"])
        XCTAssertTrue(monitor.attentionActivities.isEmpty, "listed, but it does not use the closed notch")
        XCTAssertEqual(monitor.alertQuota?.source, "gemini")
    }

    func testListingPutsWhatIsHereFirst() {
        let bar = CodexBarProvider.parse("codex\tCodex\ton\nopenrouter\tOpenRouter\toff\nbrand-new\tBrand AI\ton\nbroken line\nx\tX\tmaybe\n")
        XCTAssertEqual(bar.count, 3)
        let listing = AgentProviderListing(
            reported: AgentReportedSource.all(in: [.quota(quota("claude", 5, age: 86_400)), .activity(activity("claude-code"))]),
            modules: [
                .init(id: "claude-code", isInstalled: true, isUsable: true), .init(id: "pi", isInstalled: false, isUsable: true),
                .init(id: "droid", isInstalled: false, isUsable: false),
            ],
            codexBar: bar, visibility: AgentVisibility(), now: now
        )
        XCTAssertEqual(listing.found.map(\.name), ["Brand AI", "Claude", "Codex", "Pi"])
        XCTAssertEqual(listing.found[1].status, .limitIsOld(now.addingTimeInterval(-86_400)))
        XCTAssertEqual(listing.found[2].status, .waitingForCodexBar)
        XCTAssertEqual(listing.found[3].status, .moduleAvailable)
        XCTAssertFalse(listing.found[0].canShowActivity)
        XCTAssertTrue(listing.found[0].canShowLimit)
        XCTAssertTrue(listing.others.contains { $0.id == "factory" && $0.canShowActivity })
        XCTAssertTrue(listing.others.contains { $0.id == "openrouter" })
        XCTAssertTrue(Set(listing.found.map(\.id)).isDisjoint(with: listing.others.map(\.id)))
        XCTAssertEqual(listing.matching("brand ai").map(\.id), ["brand-new"])
    }

    func testWithoutCodexBarOrModulesThePageStillWorks() {
        let listing = AgentProviderListing(reported: [], modules: [], codexBar: [], visibility: AgentVisibility(), now: now)
        XCTAssertTrue(listing.found.isEmpty)
        XCTAssertGreaterThan(listing.others.count, 100)
    }

    @MainActor
    func testPartsUseTheirExistingSwitches() throws {
        let previous = Defaults[.showCalendar]
        defer { Defaults[.showCalendar] = previous }
        let parts = NotchPart.all(coordinator: .shared)
        XCTAssertEqual(Set(parts.map(\.id)).count, parts.count)
        try XCTUnwrap(parts.first { $0.id == "calendar" }).isOn.wrappedValue = !previous
        XCTAssertEqual(Defaults[.showCalendar], !previous)
        let ids = parts.map(\.id)
        for id in ["timers", "meetings", "notes", "screenshots", "headphones", "clipboard", "battery", "stats", "song", "microphone"] { XCTAssertTrue(ids.contains(id), id) }
    }

    @MainActor
    func testPartsOfSomethingThatIsOffCannotBeChanged() throws {
        let previous = (Defaults[.quickNotesEnabled], Defaults[.boringShelf])
        defer { (Defaults[.quickNotesEnabled], Defaults[.boringShelf]) = previous }
        for isOn in [true, false] {
            (Defaults[.quickNotesEnabled], Defaults[.boringShelf]) = (isOn, isOn)
            let parts = NotchPart.open()
            XCTAssertEqual(try XCTUnwrap(parts.first { $0.id == "clipboard" }).isEnabled, isOn)
            XCTAssertEqual(try XCTUnwrap(parts.first { $0.id == "screenshots" }).isEnabled, isOn)
        }
    }
}
