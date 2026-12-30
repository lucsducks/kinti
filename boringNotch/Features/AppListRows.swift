//
//  AppListRows.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Rows of a form with apps to leave out, by bundle identifier.
//

import AppKit
import SwiftUI

struct AppListRows: View {
    let title: LocalizedStringKey
    @Binding var apps: [String]
    @State private var isChoosingApp = false

    var body: some View {
        LabeledContent(title) {
            Button("Add App…") { isChoosingApp = true }
        }
        .fileImporter(isPresented: $isChoosingApp, allowedContentTypes: [.applicationBundle]) { result in
            guard case .success(let url) = result, let id = Bundle(url: url)?.bundleIdentifier, !apps.contains(id) else { return }
            apps.append(id)
        }
        .fileDialogDefaultDirectory(URL(fileURLWithPath: "/Applications"))
        // What is on the list without being installed would only be noise.
        ForEach(apps.compactMap(InstalledApp.init), id: \.id) { app in
            HStack(spacing: 8) {
                Image(nsImage: app.icon).resizable().frame(width: 18, height: 18)
                Text(verbatim: app.name)
                Spacer()
                Button {
                    apps.removeAll { $0 == app.id }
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
