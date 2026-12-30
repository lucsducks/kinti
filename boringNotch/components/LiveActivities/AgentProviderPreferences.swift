//
//  AgentProviderPreferences.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  What each person wants to see of every agent and provider, and in which
//  order. Only what was changed is stored; the rest follows the defaults: the
//  activity of any agent whose module is installed, and the limits of Claude
//  and Codex. Everything else is added by choice.
//

import Defaults
import Foundation

struct AgentProviderPreference: Codable, Equatable, Sendable, Defaults.Serializable {
    var activity: Bool?
    var limit: Bool?
    var notices: Bool?
}

extension Defaults.Keys {
    static let agentProviderPreferences = Key<[String: AgentProviderPreference]>("agentProviderPreferences", default: [:])
    /// Canonical ids. Empty: limits go from the highest to the lowest.
    static let agentProviderOrder = Key<[String]>("agentProviderOrder", default: [])
    static let agentLimitsVisible = Key<Bool>("agentLimitsVisible", default: true)
    /// Record id of the limit shown in Home; nil for the highest one.
    static let agentPinnedLimit = Key<String?>("agentPinnedLimit", default: nil)
    /// Set once the limits already on screen before this existed were kept.
    static let agentProvidersSeeded = Key<Bool>("agentProvidersSeeded", default: false)
    /// App version whose scripts were last copied for the installed modules.
    static let agentFeedScriptsVersion = Key<String>("agentFeedScriptsVersion", default: "")
}

/// The preferences as one value, so that the rules can be tested on their own.
struct AgentVisibility: Equatable, Sendable {
    static let limitsShownByDefault: Set<String> = ["claude", "codex"]

    var preferences: [String: AgentProviderPreference] = [:]
    var order: [String] = []
    var showsLimits = true
    var pinnedLimit: String?

    static var current: AgentVisibility {
        AgentVisibility(
            preferences: Defaults[.agentProviderPreferences], order: Defaults[.agentProviderOrder],
            showsLimits: Defaults[.agentLimitsVisible], pinnedLimit: Defaults[.agentPinnedLimit]
        )
    }

    private func preference(_ source: String) -> AgentProviderPreference? {
        preferences[AgentProviderCatalog.canonicalID(for: source)]
    }

    func showsActivity(of source: String) -> Bool { preference(source)?.activity ?? true }

    /// The provider's own switch, whatever the one for all limits says.
    func wantsLimit(of source: String) -> Bool {
        preference(source)?.limit ?? Self.limitsShownByDefault.contains(AgentProviderCatalog.canonicalID(for: source))
    }

    func showsLimit(of source: String) -> Bool { showsLimits && wantsLimit(of: source) }

    /// Whether it may use the closed notch.
    func notifies(about source: String) -> Bool { preference(source)?.notices ?? true }

    func allows(_ event: AgentEvent) -> Bool {
        switch event.kind {
        // Someone is waiting for an answer: hiding it would leave them stuck.
        case .permission: true
        case .limit: showsLimit(of: event.source) && notifies(about: event.source)
        case .waiting, .failed, .finished: showsActivity(of: event.source) && notifies(about: event.source)
        }
    }

    /// Keeps the given order until the person sets one.
    func sorted<Item>(_ items: [Item], by source: (Item) -> String) -> [Item] {
        guard !order.isEmpty else { return items }
        func rank(_ item: Item) -> Int {
            order.firstIndex(of: AgentProviderCatalog.canonicalID(for: source(item))) ?? order.count
        }
        return items.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }

    /// The pinned limit, or the highest one while the pinned one has no news.
    func homeLimit(from current: [QuotaReading]) -> QuotaReading? {
        let visible = current.filter { showsLimit(of: $0.source) }
        return visible.first { $0.id == pinnedLimit } ?? visible.max { $0.usedPercent < $1.usedPercent }
    }

    /// Providers that already had limits on screen keep them after the update.
    static func seeded(
        _ preferences: [String: AgentProviderPreference], keeping sources: [String]
    ) -> [String: AgentProviderPreference] {
        var result = preferences
        for id in Set(sources.map(AgentProviderCatalog.canonicalID)) where !limitsShownByDefault.contains(id) {
            var preference = result[id] ?? AgentProviderPreference()
            if preference.limit == nil { preference.limit = true }
            result[id] = preference
        }
        return result
    }
}

/// What the feed has about one provider, whether it is shown or not.
struct AgentReportedSource: Identifiable, Equatable, Sendable {
    let id: String
    var hasActivity = false
    var limits: [QuotaReading] = []
    var hasBalance = false
    var limitUpdatedAt: Date?

    var hasLimit: Bool { limitUpdatedAt != nil }

    static func all(in items: [FeedItem]) -> [AgentReportedSource] {
        var sources: [String: AgentReportedSource] = [:], active: Set<String> = []
        func update(_ source: String, _ change: (inout AgentReportedSource) -> Void) {
            let id = AgentProviderCatalog.canonicalID(for: source)
            change(&sources[id, default: AgentReportedSource(id: id)])
        }
        for item in items {
            switch item {
            case .activity(let activity):
                if active.insert(activity.source).inserted { update(activity.source) { $0.hasActivity = true } }
            case .quota(let quota):
                update(quota.source) {
                    $0.limits.append(quota)
                    $0.limitUpdatedAt = max($0.limitUpdatedAt ?? .distantPast, quota.updatedAt)
                }
            case .balance(let balance):
                update(balance.source) {
                    $0.hasBalance = true
                    $0.limitUpdatedAt = max($0.limitUpdatedAt ?? .distantPast, balance.updatedAt)
                }
            case .approval:
                break
            }
        }
        return sources.values.map { source in
            var source = source
            source.limits.sort { $0.id < $1.id }
            return source
        }
        .sorted { $0.id < $1.id }
    }
}
