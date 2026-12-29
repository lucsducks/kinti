//
//  AgentActivityFeedSettingsSection.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Settings for the local agent activity feed (AgentActivityFeedMonitor):
//  the feed on/off switch and, optionally, another folder.
//

import Defaults
import SwiftUI

struct AgentActivityFeedSettingsSection: View {
    @Default(.agentActivityFeedEnabled) private var enabled
    @Default(.agentActivityFeedBookmark) private var bookmark
    @Default(.agentQuotaWarningPercent) private var quotaWarningPercent
    @Default(.agentNoticesEnabled) private var noticesEnabled
    @Default(.agentApprovalsEnabled) private var approvalsEnabled
    @ObservedObject private var monitor = AgentActivityFeedMonitor.shared

    var body: some View {
        Section {
            Toggle("Show coding agents in the notch", isOn: $enabled)

            VStack(alignment: .leading, spacing: 2) {
                Toggle("Show a brief notice when something happens", isOn: $noticesEnabled)
                Text("A line comes down under the notch for about 4 seconds when an agent finishes, waits, fails or asks for permission, or a limit runs high.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .disabled(!enabled)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Feed folder")
                    Text(folderDescription)
                        .font(.caption)
                        .foregroundStyle(monitor.folderUnavailable ? .red : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                if bookmark != nil {
                    Button("Use Default") { monitor.forgetFolder() }
                } else {
                    Button("Choose Another…") { monitor.chooseFolder() }
                }
            }
        } header: {
            Text("Activity feed")
        } footer: {
            Text("Shows when your coding agents finish or wait for you, and how much of your plan limits you have used, from small status files that optional local modules write to this folder. Only the tool, the project folder name, the state and percentages are read — never prompts or output.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section {
            HStack {
                Text("Warn in the notch from")
                Spacer()
                Picker("", selection: $quotaWarningPercent) {
                    ForEach([50.0, 70.0, 80.0, 90.0, 101.0], id: \.self) { value in
                        Text(value > 100 ? String(localized: "Never") : "\(Int(value))%").tag(value)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            if monitor.quotas.isEmpty {
                Text("No limits reported yet. Install the limits module to see them here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(monitor.quotas) { quota in
                    HStack {
                        Text("\(AgentActivity.displayName(for: quota.source)) · \(AgentStyle.localizedLabel(quota.label))")
                        Spacer()
                        Text(AgentStyle.sentence(for: quota))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
        } header: {
            Text("Plan limits")
        }
        .disabled(!enabled)

        Section {
            Toggle("Answer approval requests in the notch", isOn: $approvalsEnabled)
        } header: {
            Text("Approvals")
        } footer: {
            Text("When the approvals module is installed, an agent can ask here before running a tool. Anything that can write to the feed folder can ask, so keep it private. Requests you do not answer expire and fall back to the agent's own prompt; nothing is ever allowed automatically.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .disabled(!enabled)
    }

    private var folderDescription: String {
        if monitor.folderUnavailable {
            return String(localized: "The folder can no longer be opened. Choose it again.")
        }
        if let url = monitor.folderURL {
            return url.path
        }
        return AgentActivityFeedMonitor.suggestedFolderURL.path
    }
}
