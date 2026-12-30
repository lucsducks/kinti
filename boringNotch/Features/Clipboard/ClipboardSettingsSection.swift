//
//  ClipboardSettingsSection.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import Defaults
import SwiftUI
import UniformTypeIdentifiers

extension ClipboardManager {
    static func openSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard") else { return }
        NSWorkspace.shared.open(url)
    }
}

struct ClipboardSettingsSection: View {
    @ObservedObject var clipboard = ClipboardManager.shared
    @Default(.clipboardEnabled) private var isOn
    @Default(.quickNotesEnabled) private var hasNotes
    @Default(.clipboardMaximumItems) private var maximumItems
    @Default(.clipboardMaximumHours) private var maximumHours
    @Default(.clipboardExcludedApps) private var excludedApps

    var body: some View {
        Section {
            Toggle("Clipboard history", isOn: $isOn)
            if isOn {
                if clipboard.access != .allowed {
                    LabeledContent {
                        Button("Open System Settings") { ClipboardManager.openSystemSettings() }
                    } label: {
                        Label("Choose Allow for Kinti in Paste from Other Apps", systemImage: "exclamationmark.triangle")
                    }
                }
                Picker("Keep up to", selection: $maximumItems) {
                    ForEach([10, 20, 50], id: \.self) { Text("\($0) items").tag($0) }
                }
                Picker("Forget them after", selection: $maximumHours) {
                    Text("1 hour").tag(1)
                    Text("1 day").tag(24)
                    Text("7 days").tag(168)
                }
                LabeledContent("History") {
                    Button("Erase All", role: .destructive) { clipboard.clear() }
                        .disabled(clipboard.items.isEmpty)
                }
                AppListRows(title: "Never keep copies from", apps: $excludedApps)
            }
        } header: {
            Text("Clipboard")
        } footer: {
            Text("The text you copy shows up in the Notes tab. It stays on this Mac, and turning this off erases it. What apps mark as private or temporary is left out, and so is what comes from your other devices. A password copied from an app that does not mark it is kept: add that app here.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .disabled(!hasNotes)
        .onAppear(perform: clipboard.refreshAccess)
    }
}
