//
//  AgentPanels.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  The agent feed in the open notch: the zone in the Home tab, the Agents
//  tab, and the card for a permission request.
//

import Defaults
import SwiftUI

/// Redraws ages like "5 min" now and then. Only runs while it is on screen.
private struct AgentClock<Content: View>: View {
    @ViewBuilder let content: (Date) -> Content

    var body: some View {
        TimelineView(.periodic(from: .now, by: 20)) { context in
            content(max(context.date, .now))
        }
    }
}

private struct AgentPanelTitle: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(AgentStyle.secondaryText)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct AgentStateDot: View {
    let state: AgentActivityState

    var body: some View {
        Circle()
            .fill(AgentTint(state).color)
            .frame(width: 7, height: 7)
    }
}

// MARK: - Home

/// Up to three agents, the waiting ones first, and the highest limit. Leads to
/// the Agents tab, which has the rest.
struct AgentHomeZone: View {
    static let maximumRows = 3

    @ObservedObject private var monitor = AgentActivityFeedMonitor.shared
    @ObservedObject private var board = AgentActivityFeedMonitor.shared.board
    @State private var isHovering = false

    private var waitingCount: Int { board.activities.count { $0.state == .waiting } }
    private var hiddenCount: Int { max(0, board.activities.count - Self.maximumRows) }

    var body: some View {
        Button {
            withAnimation(NotchMotion.change) { BoringViewCoordinator.shared.currentView = .agents }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.bottom, 5)
                if board.activities.isEmpty {
                    Text("No agents at work")
                        .font(.system(size: 12))
                        .foregroundStyle(AgentStyle.secondaryText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    AgentClock { now in
                        VStack(spacing: 0) {
                            ForEach(board.activities.prefix(Self.maximumRows)) { activity in
                                row(activity, now: now)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                if let quota = monitor.homeQuota {
                    limit(quota)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Show all agents")
        .accessibilityElement(children: .combine)
        .accessibilityHint("Show all agents")
    }

    private var header: some View {
        HStack(spacing: 3) {
            AgentPanelTitle(title: "Agents")
            AgentWakeBadge()
            Image(systemName: "chevron.right")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(isHovering ? .white : AgentStyle.secondaryText)
                .accessibilityHidden(true)
            Spacer(minLength: 4)
            Group {
                if waitingCount > 0 {
                    Text("\(waitingCount) waiting for you")
                        .foregroundStyle(AgentTint.waiting.color)
                } else if hiddenCount > 0 {
                    Text("\(hiddenCount) more")
                        .foregroundStyle(AgentStyle.secondaryText)
                }
            }
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1)
        }
    }

    private func row(_ activity: AgentActivity, now: Date) -> some View {
        HStack(spacing: 7) {
            AgentStateDot(state: activity.state)
            Text(activity.project)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            Text(verbatim: "\(AgentStyle.shortState(activity.state)) · \(AgentStyle.age(since: activity.updatedAt, now: now))")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(AgentStyle.secondaryText)
                .layoutPriority(1)
        }
        .lineLimit(1)
        .frame(height: 23)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(AgentStyle.sentence(for: activity)), \(AgentStyle.age(since: activity.updatedAt, now: now))"))
    }

    private func limit(_ quota: QuotaReading) -> some View {
        HStack(spacing: 7) {
            Text(verbatim: "\(AgentActivity.displayName(for: quota.source)) · \(AgentStyle.localizedLabel(quota.label))")
                .fixedSize()
            AgentQuotaBar(usedPercent: quota.usedPercent)
            Text(AgentStyle.percent(quota.usedPercent))
                .monospacedDigit()
                .fixedSize()
        }
        .font(.system(size: 11))
        .foregroundStyle(AgentStyle.secondaryText)
        .frame(height: 20)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(AgentStyle.sentence(for: quota))
    }
}

// MARK: - Tab

struct AgentsTabView: View {
    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject private var monitor = AgentActivityFeedMonitor.shared
    @ObservedObject private var board = AgentActivityFeedMonitor.shared.board
    @Default(.agentLimitsVisible) private var showsLimits

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    AgentPanelTitle(title: "Right now")
                    AgentWakeBadge()
                }
                if board.activities.isEmpty {
                    empty("No agents at work", detail: "They show up here when they start.")
                } else {
                    AgentClock { now in
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(board.activities) { row($0, now: now) }
                            }
                        }
                        .scrollIndicators(.never)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .notchEntrance()

            if showsLimits {
            Rectangle().fill(AgentStyle.separator).frame(width: 1)

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    AgentPanelTitle(title: "Plan limits")
                    Spacer(minLength: 4)
                    if !monitor.quotas.isEmpty {
                        AgentPanelTitle(title: "resets in")
                            .accessibilityHidden(true)
                    }
                }
                if monitor.quotas.isEmpty && monitor.balances.isEmpty {
                    empty("No limits reported", detail: "The limits module in Settings reads them.")
                } else {
                    AgentClock { now in
                        ScrollView {
                            AgentLimitsList(quotas: monitor.quotas, balances: monitor.balances, now: now)
                        }
                        .scrollIndicators(.never)
                    }
                }
            }
            .frame(width: 215)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .notchEntrance(step: 1)
            }
        }
        .padding(.top, 2)
        // Scrolling the lists must not count as the gesture that closes the notch.
        .onHover { vm.isHoveringCalendar = $0 && (board.activities.count > 4 || monitor.quotas.count + monitor.balances.count > 3) }
        .onDisappear { vm.isHoveringCalendar = false }
    }

    private func empty(_ title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(AgentStyle.secondaryText)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func row(_ activity: AgentActivity, now: Date) -> some View {
        HStack(spacing: 8) {
            AgentStateDot(state: activity.state)
            AgentProviderMark(source: activity.source)
                .foregroundStyle(.white.opacity(0.9))
            Text(activity.project)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .truncationMode(.middle)
            Spacer(minLength: 6)
            Text(AgentStyle.stateWithName(activity))
                .font(.system(size: 11))
                .foregroundStyle(activity.state == .waiting || activity.state == .error
                    ? AgentTint(activity.state).color : AgentStyle.secondaryText)
                .layoutPriority(1)
            Text(AgentStyle.age(since: activity.updatedAt, now: now))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(AgentStyle.secondaryText)
                .frame(width: 42, alignment: .trailing)
        }
        .lineLimit(1)
        .frame(height: 22.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(AgentStyle.sentence(for: activity)), \(AgentStyle.age(since: activity.updatedAt, now: now))"))
    }
}

// MARK: - Permission

/// Open-notch card with Allow / Deny. Deny is the safe default: nothing is
/// allowed unless the user clicks Allow before the request expires.
struct ApprovalExpandedView: View {
    static let width: CGFloat = commandWidth + 16 + ApprovalButtonStyle.width + 8
    private static let commandWidth: CGFloat = 330

    /// Lower for commands that fit in one line.
    static func height(for request: ApprovalRequest, closedHeight: CGFloat) -> CGFloat {
        closedHeight + openNotchContentPadding + (request.summary.count > 40 ? 94 : 74)
    }

    @ObservedObject private var monitor = AgentActivityFeedMonitor.shared
    let request: ApprovalRequest

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    AgentProviderMark(source: request.source)
                        .foregroundStyle(.white)
                    Text("\(AgentActivity.displayName(for: request.source)) asks for permission in \(request.project)")
                        .foregroundStyle(.white.opacity(0.8))
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    if monitor.pendingApprovals.count > 1 {
                        Text("\(monitor.pendingApprovals.count - 1) more")
                            .foregroundStyle(AgentTint.waiting.color)
                            .fixedSize()
                    }
                    Text(timerInterval: Date.now...max(.now, request.expiresAt), countsDown: true)
                        .monospacedDigit()
                        .foregroundStyle(AgentStyle.secondaryText)
                        .fixedSize()
                        .help("Without an answer, the agent asks in its own window")
                }
                .font(.system(size: 12))
                .lineLimit(1)

                Text(request.summary)
                    .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .background(.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 8))
                    .help(request.summary)
            }
            .frame(width: Self.commandWidth)

            VStack(spacing: 7) {
                Button("Allow") {
                    monitor.answer(request, with: .allow)
                }
                .buttonStyle(ApprovalButtonStyle(fill: AgentTint.finished.color, text: .black))
                Button("Deny", role: .cancel) {
                    monitor.answer(request, with: .deny)
                }
                .buttonStyle(ApprovalButtonStyle(fill: .white.opacity(0.18), text: .white))
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(.horizontal, 4)
        .frame(maxHeight: .infinity)
    }
}

private struct ApprovalButtonStyle: ButtonStyle {
    static let width: CGFloat = 92

    let fill: Color
    let text: Color

    func makeBody(configuration: Configuration) -> some View {
        ApprovalButtonBody(configuration: configuration, fill: fill, text: text)
    }
}

private struct ApprovalButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let fill: Color
    let text: Color
    @State private var isHovering = false

    var body: some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(text)
            .frame(width: ApprovalButtonStyle.width, height: 28)
            .background(fill, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .brightness(isHovering ? 0.08 : 0)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onHover { isHovering = $0 }
    }
}
