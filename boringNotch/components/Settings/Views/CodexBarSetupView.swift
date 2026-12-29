//
//  CodexBarSetupView.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  How to get plan limits out of CodexBar. Signing in and choosing providers
//  happen there; the app only explains it, because CodexBar's settings file
//  also holds API keys and is none of the app's business.
//

import AppKit
import SwiftUI

enum CodexBar {
    static let bundleIdentifier = "com.steipete.codexbar"
    static let website = URL(string: "https://github.com/steipete/CodexBar")!

    /// For the person to run: the app has no switch for this yet. CodexBar
    /// notices the change by itself.
    static let shareCommand = """
    f=~/.config/codexbar/config.json; [ -f "$f" ] || f=~/.codexbar/config.json; \
    plutil -replace shareUsageWithCLI -bool true "$f"
    """

    static var applicationURL: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
    }

    @MainActor
    static func open() {
        guard let applicationURL else {
            NSWorkspace.shared.open(website)
            return
        }
        NSWorkspace.shared.openApplication(at: applicationURL, configuration: NSWorkspace.OpenConfiguration())
    }
}

struct CodexBarSetupView: View {
    enum Problem {
        case notInstalled
        case notSharing

        init?(requirement: String) {
            switch requirement {
            case "missing-codexbar": self = .notInstalled
            case "codexbar-not-sharing": self = .notSharing
            default: return nil
            }
        }
    }

    let problem: Problem
    @State private var hasCopied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch problem {
            case .notInstalled:
                Text("Limits come from CodexBar, a free app that knows how to read them. Without it, everything else keeps working.")
                Button("Get CodexBar") { CodexBar.open() }
            case .notSharing:
                Text("CodexBar does not share its numbers yet. Paste this in Terminal once; it turns that on and changes nothing else:")
                Text(verbatim: CodexBar.shareCommand)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                HStack {
                    Button(hasCopied ? "Copied" : "Copy Command") {
                        NSPasteboard.general.clearContents()
                        hasCopied = NSPasteboard.general.setString(CodexBar.shareCommand, forType: .string)
                    }
                    Button("Open CodexBar") { CodexBar.open() }
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}
