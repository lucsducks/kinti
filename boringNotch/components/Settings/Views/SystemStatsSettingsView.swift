//
//  SystemStatsSettingsView.swift
//  boringNotch
//

import Defaults
import SwiftUI

struct SystemStatsSettingsView: View {
    var body: some View {
        Form {
            Section {
                Defaults.Toggle(key: .systemStatsEnabled) {
                    Text("Show Stats tab")
                }
            } header: {
                Text("General")
            } footer: {
                Text("Adds a tab with CPU and memory usage. Usage is only measured while that tab is open. Compact mode has no tabs, so it is not shown there.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .accentColor(.effectiveAccent)
        .navigationTitle("System Stats")
    }
}
