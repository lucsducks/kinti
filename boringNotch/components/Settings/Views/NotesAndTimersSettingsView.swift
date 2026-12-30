//
//  NotesAndTimersSettingsView.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import Defaults
import KeyboardShortcuts
import SwiftUI

struct NotesAndTimersSettingsView: View {
    @Default(.timersEnabled) private var timersEnabled
    @Default(.quickNotesEnabled) private var quickNotesEnabled

    var body: some View {
        Form {
            Section {
                Defaults.Toggle(key: .quickNotesEnabled) {
                    Text("Quick notes")
                }
                if quickNotesEnabled {
                    KeyboardShortcuts.Recorder("Quick note:", name: .quickNote)
                }
            } header: {
                Text("Notes")
            } footer: {
                Text("Write from any app: Return saves, Escape puts it away. “Alarm at 3 pm”, “timer 10 min” or “remind me to call Ana in 1 hour” set one; everything else is kept as a note. Notes stay on this Mac.")
            }

            ClipboardSettingsSection()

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
        .navigationTitle("Notes and Timers")
    }
}
