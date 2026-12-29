//
//  AgentWakeViews.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import Defaults
import SwiftUI

/// Small cup beside the title of the agents, only while it has an effect.
struct AgentWakeBadge: View {
    @ObservedObject private var wakeGuard = AgentWakeGuard.shared

    var body: some View {
        if wakeGuard.isKeepingAwake {
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 9))
                .foregroundStyle(AgentStyle.secondaryText)
                .help("Keeping this Mac awake while an agent works")
                .accessibilityLabel("Keeping this Mac awake while an agent works")
        }
    }
}

struct AgentWakeSettingsSection: View {
    @Default(.agentsKeepMacAwake) private var isOn
    @Default(.agentsKeepMacAwakeMinimumBattery) private var minimumBattery
    @Default(.agentActivityFeedEnabled) private var feedEnabled

    var body: some View {
        Section {
            Toggle("Keep the Mac awake while agents work", isOn: $isOn)
            Picker("On battery, stop below", selection: $minimumBattery) {
                ForEach([10, 20, 30, 50], id: \.self) { Text(verbatim: "\($0)%").tag($0) }
            }
            .disabled(!isOn)
        } header: {
            Text("Sleep")
        } footer: {
            Text("The display can still turn off. Closing the lid still puts the Mac to sleep. The Mac may sleep again when no agent works, or after 30 minutes without a sign of life from it. Modules installed before this version need their update in this page to report that they keep working.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .disabled(!feedEnabled)
    }
}
