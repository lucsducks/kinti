//
//  ScreenshotSettingsSection.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import Defaults
import SwiftUI

struct ScreenshotSettingsSection: View {
    @ObservedObject private var screenshots = ScreenshotShelf.shared
    @Default(.screenshotsOnShelf) private var isOn
    @Default(.boringShelf) private var shelfEnabled

    var body: some View {
        Section {
            Toggle("Put new screenshots on the shelf", isOn: Binding(get: { isOn }, set: screenshots.setEnabled))
            if isOn {
                LabeledContent {
                    Button("Change…") { Task { await screenshots.chooseFolder() } }
                } label: {
                    status
                }
            }
        } header: {
            Text("Screenshots")
        } footer: {
            Text("The files stay where macOS saves them, also when they leave the shelf. It keeps the last \(ScreenshotShelf.maximumItems). macOS saves a screenshot once its floating thumbnail is gone.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .disabled(!shelfEnabled)
        .task { screenshots.restart() }
    }

    @ViewBuilder
    private var status: some View {
        switch screenshots.status {
        case .off, .needsFolder:
            Text("Choose the folder of your screenshots")
        case .folderUnavailable:
            Label("The folder cannot be read. Choose it again.", systemImage: "exclamationmark.triangle")
        case .watching(let folder):
            Text("Folder: \(name(folder))")
        case .savedElsewhere(let current, let watched):
            Label("Watching \(name(watched)), but macOS now saves them in \(name(current))", systemImage: "exclamationmark.triangle")
        }
    }

    private func name(_ folder: URL) -> String { FileManager.default.displayName(atPath: folder.path) }
}
