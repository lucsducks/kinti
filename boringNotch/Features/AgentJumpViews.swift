//
//  AgentJumpViews.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import SwiftUI

/// A row that leads to where its agent runs.
struct AgentJumpButton<Label: View>: View {
    let activity: AgentActivity
    let now: Date
    @ViewBuilder let label: Label
    @State private var isHovering = false

    var body: some View {
        Button {
            Task {
                // Whatever has to be explained is explained in the Agents tab.
                if await AgentJump.shared.go(to: activity) != .tab {
                    withAnimation(NotchMotion.change) { BoringViewCoordinator.shared.currentView = .agents }
                }
            }
        } label: {
            label
                .contentShape(Rectangle())
                .background(.white.opacity(isHovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Go to where it runs")
        .accessibilityLabel(Text(verbatim: "\(AgentStyle.sentence(for: activity)), \(AgentStyle.age(since: activity.updatedAt, now: now))"))
        .accessibilityHint("Go to where it runs")
    }
}

/// What the last jump could not do, beside the title of the list.
struct AgentJumpMessage: View {
    @ObservedObject private var jump = AgentJump.shared

    var body: some View {
        if let message = jump.message {
            Text(verbatim: message)
                .font(.system(size: 11))
                .foregroundStyle(AgentTint.waiting.color)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(message)
        }
    }
}
