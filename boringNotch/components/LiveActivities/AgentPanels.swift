//
//  AgentPanels.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  The agent feed in the open notch: the Agents section and what takes its
//  place while one asks for permission.
//

import Defaults
import SwiftUI

/// Redraws ages like "5 min" now and then. Only runs while it is on screen.
struct AgentClock<Content: View>: View {
    @ViewBuilder let content: (Date) -> Content

    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { context in
            content(max(context.date, .now))
        }
    }
}

struct AgentStateDot: View {
    let state: AgentActivityState

    var body: some View {
        Circle()
            .fill(state == .waiting || state == .error ? AgentTint(state).color : .white.opacity(0.28))
            .frame(width: 7, height: 7)
    }
}

/// What fits in the section before "See all" is clicked.
enum AgentShortList {
    static let maximumRows = 3
    static let maximumLimits = 2

    /// The feed has the waiting ones first already.
    static func rows(_ activities: [AgentActivity]) -> [AgentActivity] {
        Array(activities.prefix(maximumRows))
    }

    /// The tightest limit of each provider, and of those the two closest to
    /// running out. The one chosen for Home is always among them.
    static func limits(_ quotas: [QuotaReading], chosen: QuotaReading?, now: Date) -> [QuotaReading] {
        let tightest = AgentLimitsList.groups(quotas, []).compactMap { group in
            group.quotas.first { $0.id == chosen?.id } ?? group.tightest(now: now)
        }
        let first = tightest.sorted {
            if ($0.id == chosen?.id) != ($1.id == chosen?.id) { return $0.id == chosen?.id }
            return $0.usedPercent > $1.usedPercent
        }
        .prefix(maximumLimits).map(\.id)
        return tightest.filter { first.contains($0.id) }
    }

    static func hidesSomething(activities: Int, limits: Int, balances: Int) -> Bool {
        activities > maximumRows || limits > maximumLimits || balances > 0
    }
}

// MARK: - Section

struct AgentsTabView: View {
    static let rowHeight: CGFloat = 34
    private static let footerHeight: CGFloat = 35

    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject private var coordinator = BoringViewCoordinator.shared
    @ObservedObject private var monitor = AgentActivityFeedMonitor.shared
    @ObservedObject private var board = AgentActivityFeedMonitor.shared.board
    @ObservedObject private var jump = AgentJump.shared
    @Default(.agentLimitsVisible) private var showsLimits
    /// What there is room for.
    let height: CGFloat

    private var quotas: [QuotaReading] { showsLimits ? monitor.quotas : [] }
    private var balances: [BalanceReading] { showsLimits ? monitor.balances : [] }

    var body: some View {
        AgentClock { now in
            if coordinator.showsWholeSection {
                everything(now: now)
            } else {
                short(now: now)
            }
        }
        // Scrolling the list must not count as the gesture that closes the notch.
        .onHover { vm.isHoveringCalendar = $0 && coordinator.showsWholeSection }
        .onDisappear { vm.isHoveringCalendar = false }
    }

    private func short(now: Date) -> some View {
        let limits = AgentShortList.limits(quotas, chosen: monitor.homeQuota, now: now)
        let hasFooter = !limits.isEmpty || jump.message != nil
        let rowHeight = min(Self.rowHeight, (height - (hasFooter ? Self.footerHeight : 0)) / CGFloat(AgentShortList.maximumRows))
        return VStack(spacing: 0) {
            if board.activities.isEmpty {
                VStack(spacing: 3) {
                    Text("No agents at work")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("They show up here when they start.")
                        .font(.system(size: 12))
                        .foregroundStyle(AgentStyle.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .combine)
                .notchEntrance()
            } else {
                rows(AgentShortList.rows(board.activities), height: rowHeight, now: now)
                Spacer(minLength: 0)
            }
            if hasFooter {
                SectionFooter {
                    if jump.message != nil {
                        AgentJumpMessage()
                    } else {
                        ForEach(limits) { limit($0) }
                    }
                }
                .notchEntrance(step: 3)
            }
        }
    }

    private func everything(now: Date) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                AgentJumpMessage()
                rows(board.activities, height: 30, namesProviders: true, now: now)
                if !quotas.isEmpty || !balances.isEmpty {
                    Text("Plan limits")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AgentStyle.secondaryText)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 10)
                        .padding(.bottom, 8)
                    AgentLimitsList(quotas: quotas, balances: balances, now: now)
                        .padding(.bottom, 8)
                }
            }
        }
        .scrollIndicators(.automatic)
        .notchEntrance()
    }

    private func rows(_ activities: [AgentActivity], height: CGFloat, namesProviders: Bool = false, now: Date) -> some View {
        // Two agents in the same project are told apart by who they are.
        let repeated = Dictionary(grouping: activities, by: \.project).filter { $0.value.count > 1 }
        return LazyVStack(spacing: 0) {
            ForEach(Array(activities.enumerated()), id: \.element.id) { index, activity in
                AgentJumpButton(activity: activity, now: now) {
                    row(activity, height: height, showsProvider: namesProviders || repeated[activity.project] != nil, now: now)
                }
                .notchEntrance(step: index)
            }
        }
    }

    private func row(_ activity: AgentActivity, height: CGFloat, showsProvider: Bool, now: Date) -> some View {
        HStack(spacing: 10) {
            AgentStateDot(state: activity.state)
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(verbatim: activity.project)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .truncationMode(.middle)
                if showsProvider {
                    Text(verbatim: activity.sourceDisplayName)
                        .font(.system(size: 12))
                        .foregroundStyle(AgentStyle.secondaryText)
                }
            }
            Spacer(minLength: 8)
            Text(verbatim: AgentStyle.stateWithAge(activity, now: now))
                .font(.system(size: 13, weight: activity.state == .waiting ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(activity.state == .waiting || activity.state == .error
                    ? AgentTint(activity.state).color : AgentStyle.secondaryText)
                .layoutPriority(1)
        }
        .lineLimit(1)
        .frame(height: height)
    }

    private func limit(_ quota: QuotaReading) -> some View {
        HStack(spacing: 9) {
            Text(verbatim: AgentActivity.displayName(for: quota.source))
                .fixedSize()
            AgentQuotaBar(usedPercent: quota.usedPercent, isStale: AgentActivityFeed.isStale(quota, now: .now))
            Text(AgentStyle.percent(quota.usedPercent))
                .monospacedDigit()
                .fixedSize()
        }
        .help(AgentStyle.sentence(for: quota))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AgentStyle.sentence(for: quota))
    }
}

/// One quiet line at the end of a section.
struct SectionFooter<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 22) {
            content.frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 12))
        .foregroundStyle(AgentStyle.secondaryText)
        .lineLimit(1)
        .frame(height: 16)
        .padding(.top, 9)
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.09)).frame(height: 1) }
        .padding(.top, 8)
    }
}

extension AgentStyle {
    /// "waits for you", "working · 4 min".
    static func stateWithAge(_ activity: AgentActivity, now: Date) -> String {
        guard activity.state != .waiting else { return shortState(.waiting) }
        return "\(shortState(activity.state)) · \(age(since: activity.updatedAt, now: now))"
    }
}

// MARK: - Permission

/// Allow or Deny, the command first. Deny is the safe default: nothing is
/// allowed unless the user clicks Allow before the request expires.
struct ApprovalExpandedView: View {
    @ObservedObject private var monitor = AgentActivityFeedMonitor.shared
    let request: ApprovalRequest

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(request.summary)
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(.white)
                .lineLimit(3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                .help(request.summary)
                .notchEntrance()

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: request.project)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .truncationMode(.middle)
                    HStack(spacing: 4) {
                        Text(verbatim: AgentActivity.displayName(for: request.source))
                        Text(verbatim: "·")
                        Text(timerInterval: Date.now...max(.now, request.expiresAt), countsDown: true)
                            .monospacedDigit()
                            .help("Without an answer, the agent asks in its own window")
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(AgentStyle.secondaryText)
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
                Spacer(minLength: 8)
                Button("Deny", role: .cancel) { monitor.answer(request, with: .deny) }
                    .buttonStyle(NotchButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button("Allow") { monitor.answer(request, with: .allow) }
                    .buttonStyle(NotchButtonStyle(isProminent: true))
            }
            .notchEntrance(step: 1)
        }
        .padding(.top, 6)
        .padding(.bottom, 8)
        .frame(maxHeight: .infinity)
    }
}

/// Beside the hardware's notch meanwhile.
struct ApprovalHeader: View {
    @ObservedObject private var monitor = AgentActivityFeedMonitor.shared

    var body: some View {
        HeaderStrip {
            Text("Permission")
                .foregroundStyle(AgentTint.waiting.color)
                .accessibilityAddTraits(.isHeader)
        } trailing: {
            if monitor.pendingApprovals.count > 1 {
                Text("\(monitor.pendingApprovals.count - 1) more")
            }
        }
    }
}
