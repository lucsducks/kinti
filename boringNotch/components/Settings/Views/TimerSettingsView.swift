//
//  TimerSettingsView.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import Defaults
import SwiftUI

struct TimerSettingsView: View {
    @Default(.timersEnabled) private var timersEnabled

    var body: some View {
        Form {
            Section {
                Defaults.Toggle(key: .timersEnabled) {
                    Text("Timers and alarms")
                }
                if timersEnabled {
                    Defaults.Toggle(key: .countdownSound) {
                        Text("Play a sound when the time is up")
                    }
                }
            } header: {
                Text("Timers")
            } footer: {
                Text("Start one with the clock button in the open notch. Turning this off cancels the ones that are running.")
            }
        }
        .formStyle(.grouped)
        .accentColor(.effectiveAccent)
        .navigationTitle("Timers")
    }
}
