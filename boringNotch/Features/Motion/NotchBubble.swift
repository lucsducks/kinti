//
//  NotchBubble.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  The second activity. The closed notch never shows more than two things:
//  the one on top of the stack, and in the bubble the one that matters most
//  of the others. The rest can still be swiped to.
//

import SwiftUI

enum NotchBubble {
    /// What the bubble shows, or nil when there is nothing worth it. Whatever
    /// is only nice to know, like music or an agent that finished, stays in
    /// the stack.
    static func second(in items: [LiveActivityItem], selected: Int) -> LiveActivityItem? {
        guard items.indices.contains(selected) else { return nil }
        let others = items.enumerated().filter { $0.offset != selected }.map(\.element)
        return others.min { rank($0) < rank($1) }.flatMap { rank($0) < .max ? $0 : nil }
    }

    private static func rank(_ item: LiveActivityItem) -> Int {
        switch item {
        case .countdown: 0
        case .approval: 1
        case .waitingAgents: 2
        case .agent(let activity): activity.state == .waiting ? 2 : .max
        case .notification, .quota, .music: .max
        }
    }
}

struct NotchBubbleView: View {
    let item: LiveActivityItem

    var body: some View {
        if case .countdown(let countdown) = item {
            CountdownBubble(countdown: countdown)
        } else if let pill = item.agentPill {
            HStack(spacing: 5) {
                Image(systemName: pill.sourceSymbol)
                    .foregroundStyle(.white.opacity(0.92))
                AgentPillBadge(badge: pill.badge, iconSize: 12)
            }
            .font(.system(size: 12, weight: .semibold))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(pill.description)
            .accessibilityAddTraits(.isButton)
            .help(pill.description)
        }
    }
}
