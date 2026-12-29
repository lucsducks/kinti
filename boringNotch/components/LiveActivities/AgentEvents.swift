//
//  AgentEvents.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Tells what is new between two readings of the agent feed, so the closed
//  notch can announce each event once, and groups what happens together.
//
//  Foundation only, so it can be unit-tested without the app.
//

import Foundation

struct AgentEvent: Equatable, Sendable {
    /// Most urgent first.
    enum Kind: Int, Sendable, CaseIterable {
        case permission
        case waiting
        case failed
        case limit
        case finished
    }

    let kind: Kind
    /// The feed record it comes from.
    let recordID: String
    let source: String
    /// Empty for limits.
    let project: String
    /// Name of the limit's window, for limits.
    var label = ""
    var usedPercent: Double = 0
}

/// Remembers what was seen. The first reading is the starting point and never
/// announces anything, so restarting the app repeats nothing.
struct AgentEventTracker {
    /// Older records are not news, e.g. after the Mac wakes up.
    static let maximumAge: TimeInterval = 120
    /// How far a limit has to fall before reaching the threshold is news again.
    static let quotaMargin: Double = 5

    private struct Mark {
        var state: AgentActivityState
        var updatedAt: Date
    }

    private var hasStarted = false
    private var activities: [String: Mark] = [:]
    /// Seen requests and when they expire.
    private var approvals: [String: Date] = [:]
    /// Limits already announced, with the threshold they reached.
    private var announcedQuotas: [String: Double] = [:]

    mutating func newEvents(
        in items: [FeedItem], approvalsEnabled: Bool, quotaThreshold: Double, now: Date
    ) -> [AgentEvent] {
        var events: [AgentEvent] = []
        var present = Set<String>()

        for item in items {
            switch item {
            case .activity(let activity):
                present.insert(activity.id)
                if let event = note(activity, now: now) { events.append(event) }
            case .approval(let request):
                guard approvals.updateValue(request.expiresAt, forKey: request.id) == nil,
                      approvalsEnabled, request.expiresAt > now else { continue }
                events.append(AgentEvent(
                    kind: .permission, recordID: request.id, source: request.source, project: request.project
                ))
            case .quota, .balance:
                break
            }
        }
        for quota in AgentActivityFeed.currentQuotas(from: items, now: now) {
            if let event = note(quota, threshold: quotaThreshold) { events.append(event) }
        }

        // Records that are gone and too old to be announced again.
        activities = activities.filter { present.contains($0.key) || now.timeIntervalSince($0.value.updatedAt) <= 2 * Self.maximumAge }
        approvals = approvals.filter { $0.value > now }

        defer { hasStarted = true }
        return hasStarted ? AgentNotice.condensed(events) : []
    }

    private mutating func note(_ activity: AgentActivity, now: Date) -> AgentEvent? {
        let previous = activities.updateValue(
            Mark(state: activity.state, updatedAt: activity.updatedAt), forKey: activity.id
        )
        let age = now.timeIntervalSince(activity.updatedAt)
        guard age >= -60, age <= Self.maximumAge else { return nil }

        if let previous, previous.state == activity.state {
            // Codex only reports finished turns, so a later one is a new event.
            // Being told again that an agent still waits is not.
            guard activity.state == .done || activity.state == .error,
                  activity.updatedAt > previous.updatedAt else { return nil }
        }
        let kind: AgentEvent.Kind
        switch activity.state {
        case .running: return nil
        case .waiting: kind = .waiting
        case .done: kind = .finished
        case .error: kind = .failed
        }
        return AgentEvent(kind: kind, recordID: activity.id, source: activity.source, project: activity.project)
    }

    private mutating func note(_ quota: QuotaReading, threshold: Double) -> AgentEvent? {
        if quota.usedPercent >= threshold {
            guard announcedQuotas[quota.id] == nil else { return nil }
            announcedQuotas[quota.id] = threshold
            return AgentEvent(
                kind: .limit, recordID: quota.id, source: quota.source, project: "",
                label: quota.label, usedPercent: quota.usedPercent
            )
        }
        if let announced = announcedQuotas[quota.id],
           quota.usedPercent < announced - Self.quotaMargin || announced != threshold {
            announcedQuotas[quota.id] = nil
        }
        return nil
    }
}

/// One or more events shown together under the closed notch.
struct AgentNotice: Equatable, Sendable {
    static let duration: Duration = .seconds(4)

    /// Never empty; most urgent first.
    let events: [AgentEvent]

    init?(events: [AgentEvent]) {
        guard !events.isEmpty else { return nil }
        self.events = Self.condensed(events)
    }

    func adding(_ newer: [AgentEvent]) -> AgentNotice? {
        AgentNotice(events: events + newer)
    }

    /// The kind all events share, if they do.
    var sharedKind: AgentEvent.Kind? {
        let kinds = Set(events.map(\.kind))
        return kinds.count == 1 ? kinds.first : nil
    }

    /// Project names without repeats, in order.
    var projects: [String] {
        var seen = Set<String>()
        return events.map(\.project).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Keeps the latest event per record. Claude Code reports a permission
    /// prompt as "waiting" too; the request itself says more.
    static func condensed(_ events: [AgentEvent]) -> [AgentEvent] {
        var latest: [AgentEvent] = []
        for event in events {
            latest.removeAll { $0.recordID == event.recordID }
            latest.append(event)
        }
        let asking = latest.filter { $0.kind == .permission }
        latest.removeAll { event in
            event.kind == .waiting && asking.contains { $0.source == event.source && $0.project == event.project }
        }
        return latest.enumerated()
            .sorted { ($0.element.kind.rawValue, $0.offset) < ($1.element.kind.rawValue, $1.offset) }
            .map(\.element)
    }
}
