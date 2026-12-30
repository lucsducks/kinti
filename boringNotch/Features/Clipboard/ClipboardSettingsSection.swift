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
    @State private var isChoosingApp = false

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
                apps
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
        .fileImporter(isPresented: $isChoosingApp, allowedContentTypes: [.applicationBundle]) { result in
            guard case .success(let url) = result, let id = Bundle(url: url)?.bundleIdentifier, !excludedApps.contains(id) else { return }
            excludedApps.append(id)
        }
        .fileDialogDefaultDirectory(URL(fileURLWithPath: "/Applications"))
    }

    @ViewBuilder
    private var apps: some View {
        LabeledContent("Never keep copies from") {
            Button("Add App…") { isChoosingApp = true }
        }
        // Password managers that are not installed are on the list too, but would only be noise.
        ForEach(excludedApps.compactMap(InstalledApp.init), id: \.id) { app in
            HStack(spacing: 8) {
                Image(nsImage: app.icon).resizable().frame(width: 18, height: 18)
                Text(verbatim: app.name)
                Spacer()
                Button {
                    excludedApps.removeAll { $0 == app.id }
                } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
                .help("Remove \(app.name)")
                .accessibilityLabel("Remove \(app.name)")
            }
        }
    }

    private struct InstalledApp {
        let id: String
        let name: String
        let icon: NSImage

        init?(id: String) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            self.id = id
            name = FileManager.default.displayName(atPath: url.path)
            icon = NSWorkspace.shared.icon(forFile: url.path)
        }
    }
}
