//
//  AgentFeedModulesView.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  One-click install of the optional agent-feed modules. The sandboxed app
//  asks its XPC helper to run the bundled notch-feed installer, which backs
//  up every file it changes. Nothing is installed until the user clicks.
//

import Defaults
import SwiftUI

struct AgentFeedModule: Identifiable {
    enum Category: CaseIterable {
        case agents
        case usage
        case development

        var title: LocalizedStringKey {
            switch self {
            case .agents: "Agents"
            case .usage: "Usage"
            case .development: "Development"
            }
        }
    }

    let id: String
    let category: Category
    let name: String
    let summary: String
    /// None for agents that are shown with their initials.
    var symbol: String?
    /// Whether it was run against the real agent, not only against what the
    /// agent's documentation says it sends.
    var isTried = true

    private static func agent(_ id: String, _ summary: String, isTried: Bool = true) -> AgentFeedModule {
        AgentFeedModule(
            id: id, category: .agents, name: AgentProviderCatalog.name(for: id), summary: summary, isTried: isTried
        )
    }

    private static let fullSummary = String(localized: "Shows when it works, waits for you or finishes.")
    private static let noWaitingSummary = String(localized: "Shows when it works or finishes. It does not say when it waits for you.")

    static let catalog: [AgentFeedModule] = [
        AgentFeedModule(
            id: "claude-code",
            category: .agents,
            name: "Claude Code",
            summary: String(localized: "Shows when Claude Code works, waits for you or finishes."),
            symbol: "sparkles"
        ),
        AgentFeedModule(
            id: "approvals",
            category: .agents,
            name: String(localized: "Approvals from the notch"),
            summary: String(localized: "Allow or deny Claude Code's tool requests from the notch. Requests you do not answer go back to Claude's own prompt."),
            symbol: "hand.raised"
        ),
        AgentFeedModule(
            id: "codex",
            category: .agents,
            name: "Codex",
            summary: String(localized: "Shows when Codex works, waits for you or finishes. After installing, accept Kinti's hooks with /hooks in Codex. A notify program you already use keeps working."),
            symbol: "curlybraces"
        ),
        agent("opencode", fullSummary),
        agent("pi", fullSummary),
        agent("hermes", fullSummary),
        agent("qwen", fullSummary),
        agent("gemini", fullSummary, isTried: false),
        agent("copilot", fullSummary, isTried: false),
        agent("grok", fullSummary, isTried: false),
        agent("droid", fullSummary, isTried: false),
        agent("kiro", fullSummary, isTried: false),
        agent("cursor", noWaitingSummary, isTried: false),
        agent("antigravity", noWaitingSummary, isTried: false),
        agent("amp", noWaitingSummary, isTried: false),
        AgentFeedModule(
            id: "limits",
            category: .usage,
            name: String(localized: "Plan limits"),
            summary: String(localized: "The limits and balances of every provider you turned on in CodexBar, read every 5 minutes."),
            symbol: "gauge.with.dots.needle.50percent"
        ),
        AgentFeedModule(
            id: "github",
            category: .development,
            name: String(localized: "GitHub pull requests"),
            summary: String(localized: "CI results and requested changes on your open pull requests, read-only through the GitHub CLI."),
            symbol: "arrow.triangle.pull"
        ),
    ]
}

@MainActor
final class AgentFeedModuleStore: ObservableObject {
    static let shared = AgentFeedModuleStore()

    struct ModuleState: Equatable {
        var installed: Bool
        /// Set up by an older version, without the hooks added since.
        var isOutdated = false
        /// "ok", or the requirement that is missing on this Mac.
        var requirement: String
    }

    struct Message: Equatable {
        let module: String
        let text: String
        let isError: Bool
    }

    @Published private(set) var states: [String: ModuleState] = [:]
    @Published private(set) var busyModule: String?
    @Published private(set) var message: Message?
    @Published private(set) var helperUnavailable = false

    private init() {}

    var isBusy: Bool { busyModule != nil }

    func reload() async {
        guard let result = await XPCHelperClient.shared.runAgentFeedCommand("status") else {
            helperUnavailable = true
            return
        }
        helperUnavailable = false
        var parsed: [String: ModuleState] = [:]
        for line in result.output.split(separator: "\n") {
            let fields = line.split(separator: "\t").map(String.init)
            guard fields.count == 3 else { continue }
            parsed[fields[0]] = ModuleState(
                installed: fields[1] != "absent", isOutdated: fields[1] == "outdated", requirement: fields[2]
            )
        }
        states = parsed
        syncSwitchesOnce()
    }

    /// Modules installed outside this section (terminal, another build) left
    /// the switches off. Match them once; afterwards the user's choice stays.
    private func syncSwitchesOnce() {
        guard !Defaults[.agentFeedModulesSynced], !states.isEmpty else { return }
        Defaults[.agentFeedModulesSynced] = true
        if states.values.contains(where: \.installed) { Defaults[.agentActivityFeedEnabled] = true }
        if states["approvals"]?.installed == true { Defaults[.agentApprovalsEnabled] = true }
    }

    func install(_ module: String) async {
        await run("install", module)
    }

    func uninstall(_ module: String) async {
        await run("uninstall", module)
    }

    /// Installs every module this Mac can run and that is not installed yet.
    func installAvailable() async {
        for module in AgentFeedModule.catalog {
            guard module.isTried, let state = states[module.id], !state.installed, state.requirement == "ok" else { continue }
            await run("install", module.id)
            if message?.isError == true { break }
        }
    }

    private func run(_ command: String, _ module: String) async {
        guard busyModule == nil else { return }
        busyModule = module
        message = nil
        defer { busyModule = nil }

        guard let result = await XPCHelperClient.shared.runAgentFeedCommand(command, module: module) else {
            helperUnavailable = true
            message = Message(module: module, text: String(localized: "Boring Notch's helper is not responding. Restart the app and try again."), isError: true)
            return
        }

        let lines = result.output
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("Respaldo:") && !$0.hasPrefix("Backup:") }
        let failed = result.status != 0
        let text = failed ? lines.suffix(3).joined(separator: "\n") : (lines.last ?? "")
        message = Message(module: module, text: text, isError: failed)

        if !failed {
            if command == "install" {
                Defaults[.agentActivityFeedEnabled] = true
                if module == "approvals" { Defaults[.agentApprovalsEnabled] = true }
            } else if module == "approvals" {
                Defaults[.agentApprovalsEnabled] = false
            }
            AgentActivityFeedMonitor.shared.refresh()
        }
        await reload()
    }
}

/// Settings → Catalog: optional apps on top, their options below.
struct CatalogSettingsView: View {
    var body: some View {
        Form {
            AgentFeedModulesSection()
            AgentActivityFeedSettingsSection()
            AgentWakeSettingsSection()
        }
        .formStyle(.grouped)
        .navigationTitle("Catalog")
        .task { await AgentFeedModuleStore.shared.reload() }
    }
}

struct AgentFeedModulesSection: View {
    @ObservedObject private var store = AgentFeedModuleStore.shared

    var body: some View {
        Section {
            HStack {
                Text("Add only what you use. Each app is set up with one click.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Install all available") {
                    Task { await store.installAvailable() }
                }
                .disabled(store.isBusy || !hasInstallable)
            }
            if store.helperUnavailable {
                Text("Boring Notch's helper is not responding. Restart the app and try again.")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }

        ForEach(AgentFeedModule.Category.allCases, id: \.self) { category in
            Section {
                let modules = AgentFeedModule.catalog.filter { $0.category == category }
                ForEach(modules.filter { !isAbsentAgent($0) }) { row(for: $0) }
                let absent = modules.filter(isAbsentAgent)
                if !absent.isEmpty {
                    DisclosureGroup("Not on this Mac (\(absent.count))") {
                        ForEach(absent) { row(for: $0) }
                    }
                }
            } header: {
                Text(category.title)
            } footer: {
                if category == AgentFeedModule.Category.allCases.last {
                    Text("Each module changes only its own entries and keeps a backup next to every file it edits (….bak-notch-feed-…). Remove a module here to undo it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func isAbsentAgent(_ module: AgentFeedModule) -> Bool {
        guard let state = store.states[module.id] else { return false }
        return state.requirement == "missing-agent" && !state.installed
    }

    private var hasInstallable: Bool {
        AgentFeedModule.catalog.contains { module in
            guard let state = store.states[module.id] else { return false }
            return module.isTried && !state.installed && state.requirement == "ok"
        }
    }

    @ViewBuilder
    private func row(for module: AgentFeedModule) -> some View {
        let state = store.states[module.id]
        HStack(alignment: .top, spacing: 10) {
            Group {
                if let symbol = module.symbol {
                    Image(systemName: symbol).font(.title3)
                } else {
                    AgentProviderMark(source: module.id, size: 22)
                }
            }
            .frame(width: 26)
            .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(module.name)
                Text(module.summary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !module.isTried {
                    Text("Made from its official documentation; not tried with the agent itself yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let problem = CodexBarSetupView.Problem(requirement: state?.requirement ?? "") {
                    CodexBarSetupView(problem: problem)
                } else if let requirement = state?.requirement, requirement != "ok", state?.installed != true {
                    Label(Self.requirementText(requirement), systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if let message = store.message, message.module == module.id, !message.text.isEmpty {
                    Text(message.text)
                        .font(.caption)
                        .foregroundStyle(message.isError ? .red : .green)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            controls(for: module, state: state)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func controls(for module: AgentFeedModule, state: AgentFeedModuleStore.ModuleState?) -> some View {
        if store.busyModule == module.id {
            ProgressView().controlSize(.small)
        } else if let state {
            if state.installed {
                HStack(spacing: 8) {
                    if state.isOutdated {
                        Button("Update") { Task { await store.install(module.id) } }
                            .buttonStyle(.borderedProminent)
                            .disabled(store.isBusy)
                            .help("Adds what this version can show, such as when the agent is working")
                    } else {
                        Label("Installed", systemImage: "checkmark.circle.fill")
                            .labelStyle(.titleAndIcon)
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                    Button("Remove") { Task { await store.uninstall(module.id) } }
                        .disabled(store.isBusy)
                }
            } else {
                Button("Install") { Task { await store.install(module.id) } }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isBusy || state.requirement != "ok")
            }
        } else {
            ProgressView().controlSize(.small)
        }
    }

    static func requirementText(_ requirement: String) -> String {
        switch requirement {
        case "missing-claude": String(localized: "Needs Claude Code on this Mac.")
        case "missing-codex": String(localized: "Needs Codex on this Mac.")
        case "missing-agent": String(localized: "Not found on this Mac.")
        case "missing-gh": String(localized: "Needs the GitHub CLI: brew install gh")
        case "gh-signed-out": String(localized: "Sign in to the GitHub CLI first: gh auth login")
        default: requirement
        }
    }
}
