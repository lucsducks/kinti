//
//  AgentLimitsTests.swift
//  boringNotchTests
//
//  Provider names, balances, old readings and grouping. All data is made up.
//

import XCTest
@testable import boringNotch

final class AgentLimitsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func quota(
        _ source: String, _ label: String = "Weekly", _ used: Double = 50, age: TimeInterval = 60, reset: TimeInterval? = 3600
    ) -> QuotaReading {
        QuotaReading(
            id: "limits-\(source)-\(label)", source: source, label: label, usedPercent: used,
            resetsAt: reset.map(now.addingTimeInterval), updatedAt: now.addingTimeInterval(-age)
        )
    }

    private func balance(_ remaining: Double, _ unit: String) -> BalanceReading {
        BalanceReading(id: "b", source: "openrouter", label: "Credits", remaining: remaining, unit: unit, updatedAt: now)
    }

    func testNamesOfAgentsAndProvidersAgree() {
        XCTAssertEqual(AgentProviderCatalog.name(for: "claude-code"), "Claude")
        XCTAssertEqual(AgentProviderCatalog.canonicalID(for: "claude-code"), AgentProviderCatalog.canonicalID(for: "claude"))
        XCTAssertEqual(AgentProviderCatalog.name(for: "droid"), AgentProviderCatalog.name(for: "factory"))
        XCTAssertGreaterThan(AgentProviderCatalog.names.count, 115)
        XCTAssertTrue(AgentProviderCatalog.names.allSatisfy { !$0.value.isEmpty && $0.key == $0.key.lowercased() })
    }

    func testUnknownProviderGetsAReadableNameAndInitials() {
        XCTAssertFalse(AgentProviderCatalog.isKnown("brand-new_agent"))
        XCTAssertEqual(AgentProviderCatalog.name(for: "brand-new_agent"), "Brand New Agent")
        XCTAssertEqual(AgentProviderCatalog.initials(for: "brand-new_agent"), "BN")
        XCTAssertEqual(AgentProviderCatalog.initials(for: "openrouter"), "OR")
        XCTAssertEqual(AgentProviderCatalog.initials(for: "gemini"), "GE")
        XCTAssertEqual(AgentProviderCatalog.initials(for: "---"), "?")
        XCTAssertEqual(AgentProviderCatalog.name(for: "MyTool"), "MyTool")
    }

    func testSearchFindsIDsAndFormerNames() {
        XCTAssertTrue(AgentProviderCatalog.matches("cursor", search: "cursor"))
        XCTAssertTrue(AgentProviderCatalog.matches("cursor", search: "grok bu"))
        XCTAssertTrue(AgentProviderCatalog.matches("claude-code", search: "CLAUDE"))
        XCTAssertFalse(AgentProviderCatalog.matches("codex", search: "gemini"))
        XCTAssertTrue(AgentProviderCatalog.matches("codex", search: "  "))
    }

    func testBalanceIsParsedAndNeverBecomesAPercentage() {
        let data = Data(#"{"v":1,"kind":"balance","source":"openrouter","label":"Credits","remaining":12.4,"unit":"USD","updatedAt":1800000000}"#.utf8)
        guard case .balance(let balance)? = AgentActivityFeed.parseItem(data, id: "limits-openrouter-balance") else {
            return XCTFail("expected a balance")
        }
        XCTAssertEqual(balance.remaining, 12.4)
        XCTAssertTrue(AgentActivityFeed.currentQuotas(from: [.balance(balance)], now: now).isEmpty)
        XCTAssertFalse(AgentStyle.amount(balance).contains("%"))
        XCTAssertNil(AgentActivityFeed.parseItem(
            Data(#"{"kind":"balance","source":"x","label":"Credits","updatedAt":1800000000}"#.utf8), id: "x"
        ), "no number, no record")
    }

    func testAmounts() {
        XCTAssertTrue(AgentStyle.amount(balance(112, "tokens")).hasSuffix("112 tokens"))
        XCTAssertEqual(AgentStyle.amount(balance(3, "")), "3")
        XCTAssertNotEqual(AgentStyle.amount(balance(3, "USD")), "3 USD")
    }

    func testOldLimitsAreListedAndMarkedButNotCurrent() {
        let old = quota("claude", age: 3 * 86_400), ancient = quota("codex", age: 9 * 86_400)
        let items: [FeedItem] = [.quota(old), .quota(ancient), .quota(quota("gemini", "Pro", 10))]
        XCTAssertEqual(AgentActivityFeed.listedQuotas(from: items, now: now).map(\.source), ["claude", "gemini"])
        XCTAssertEqual(AgentActivityFeed.currentQuotas(from: items, now: now).map(\.source), ["gemini"])
        XCTAssertTrue(AgentActivityFeed.isStale(old, now: now))
        XCTAssertFalse(AgentActivityFeed.isStale(quota("codex"), now: now))
        XCTAssertTrue(AgentActivityFeed.isStale(quota("codex", reset: -60), now: now), "it already reset")
    }

    func testEqualLimitsKeepTheirPlace() {
        let items = [quota("b"), quota("a"), quota("c", "Weekly", 90)].map(FeedItem.quota)
        XCTAssertEqual(AgentActivityFeed.listedQuotas(from: items, now: now).map(\.source), ["c", "a", "b"])
        XCTAssertEqual(AgentActivityFeed.listedQuotas(from: items.reversed(), now: now).map(\.source), ["c", "a", "b"])
    }

    func testLimitsAreGroupedByProvider() {
        let groups = AgentLimitsList.groups(
            [quota("codex", "Weekly", 90), quota("claude"), quota("codex", "Session", 5)], [balance(4, "USD")]
        )
        XCTAssertEqual(groups.map(\.id), ["codex", "claude", "openrouter"])
        XCTAssertEqual(groups[0].quotas.map(\.label), ["Weekly", "Session"])
        XCTAssertEqual(groups[2].balances.count, 1)
    }
}
