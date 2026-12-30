//
//  WhatToShowSettingsView.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  One place to choose what the notch shows. The switches are the same ones
//  the other pages have, not copies of them.
//

import Defaults
import SwiftUI

/// One part of the notch that can be shown or not. A new feature joins the
/// page by adding its line to `NotchPart.all`.
struct NotchPart: Identifiable {
    let id: String
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?
    let symbol: String
    let isOn: Binding<Bool>
    /// Part of another one, which has to be on.
    var isEnabled = true
    var isIndented = false

    @MainActor
    static func all(coordinator: BoringViewCoordinator) -> [NotchPart] {
        closed(coordinator: coordinator) + open()
    }

    /// What comes by itself.
    @MainActor
    static func closed(coordinator: BoringViewCoordinator) -> [NotchPart] {
        [
            NotchPart(
                id: "music", title: "Music", symbol: "music.note",
                isOn: Binding(get: { coordinator.musicLiveActivityEnabled }, set: { coordinator.musicLiveActivityEnabled = $0 })
            ),
            NotchPart(
                id: "song", title: "New songs", detail: "The title comes down for a moment when the song changes",
                symbol: "text.below.photo", isOn: .defaults(.enableSneakPeek), isEnabled: coordinator.musicLiveActivityEnabled, isIndented: true
            ),
            NotchPart(
                id: "agent-notices", title: "Agent notices", detail: "A line under the notch for a few seconds",
                symbol: "text.bubble", isOn: .defaults(.agentNoticesEnabled), isEnabled: Defaults[.agentActivityFeedEnabled]
            ),
            NotchPart(
                id: "meetings", title: "Meeting notice", detail: "Minutes before it starts. Needs access to Calendar",
                symbol: "video", isOn: .defaults(.meetingNotices)
            ),
            NotchPart(
                id: "notifications", title: "Notifications from apps", detail: "Choose the apps in Notifications",
                symbol: "bell.badge", isOn: .defaults(.notificationLiveActivity)
            ),
            NotchPart(id: "power", title: "Charging notices", symbol: "battery.100.bolt", isOn: .defaults(.showPowerStatusNotifications)),
            NotchPart(
                id: "headphones", title: "Battery of headphones", detail: "For a moment, when they connect",
                symbol: "headphones", isOn: .defaults(.headphoneBatteryNotices)
            ),
        ]
    }

    /// What is there when it opens.
    @MainActor
    static func open() -> [NotchPart] {
        let agents = Defaults[.agentActivityFeedEnabled], notes = Defaults[.quickNotesEnabled], shelf = Defaults[.boringShelf]
        return [
            NotchPart(id: "calendar", title: "Calendar", symbol: "calendar", isOn: .defaults(.showCalendar)),
            NotchPart(id: "agents", title: "Coding agents", symbol: "sparkles", isOn: .defaults(.agentActivityFeedEnabled)),
            NotchPart(
                id: "limits", title: "Plan limits", symbol: "gauge.with.dots.needle.50percent",
                isOn: .defaults(.agentLimitsVisible), isEnabled: agents, isIndented: true
            ),
            NotchPart(id: "shelf", title: "Shelf", symbol: "tray", isOn: .defaults(.boringShelf)),
            NotchPart(
                id: "screenshots", title: "New screenshots on the shelf", detail: "Asks once for the folder they are in",
                symbol: "camera.viewfinder",
                isOn: Binding(get: { Defaults[.screenshotsOnShelf] }, set: { ScreenshotShelf.shared.setEnabled($0) }), isEnabled: shelf, isIndented: true
            ),
            NotchPart(id: "notes", title: "Quick notes", symbol: "note.text", isOn: .defaults(.quickNotesEnabled)),
            NotchPart(
                id: "clipboard", title: "Clipboard history", detail: "In Notes. Turning it off erases it",
                symbol: "doc.on.clipboard", isOn: .defaults(.clipboardEnabled), isEnabled: notes, isIndented: true
            ),
            NotchPart(
                id: "timers", title: "Timers and alarms", detail: "Turning them off cancels the ones that are running",
                symbol: "timer", isOn: .defaults(.timersEnabled)
            ),
            NotchPart(id: "battery", title: "Battery of this Mac", detail: "Beside the name in Home", symbol: "battery.75percent", isOn: .defaults(.showBatteryIndicator)),
            NotchPart(id: "stats", title: "System Stats", symbol: "cpu", isOn: .defaults(.systemStatsEnabled)),
            NotchPart(
                id: "microphone", title: "Microphone button", detail: "Mutes it for every app. Set a shortcut in Shortcuts",
                symbol: "mic", isOn: .defaults(.showMicrophoneButton)
            ),
        ]
    }
}

private extension Binding where Value == Bool {
    static func defaults(_ key: Defaults.Key<Bool>) -> Binding<Bool> {
        Binding(get: { Defaults[key] }, set: { Defaults[key] = $0 })
    }
}

struct WhatToShowSettingsView: View {
    @ObservedObject private var coordinator = BoringViewCoordinator.shared
    @ObservedObject private var monitor = AgentActivityFeedMonitor.shared
    @ObservedObject private var board = AgentActivityFeedMonitor.shared.board
    @ObservedObject private var store = AgentFeedModuleStore.shared
    // Read here so that the page follows changes made elsewhere.
    @Default(.showCalendar) private var showsCalendar
    @Default(.agentActivityFeedEnabled) private var showsAgents
    @Default(.agentLimitsVisible) private var showsLimits
    @Default(.agentNoticesEnabled) private var agentNotices
    @Default(.notificationLiveActivity) private var notifications
    @Default(.showPowerStatusNotifications) private var powerNotices
    @Default(.boringShelf) private var showsShelf
    @Default(.systemStatsEnabled) private var showsStats
    @Default(.showMicrophoneButton) private var showsMicrophone
    @Default(.showBatteryIndicator) private var showsBattery
    @Default(.enableSneakPeek) private var showsSongs
    @Default(.settingsIconInNotch) private var hasSettingsButton
    @Default(.quickNotesEnabled) private var showsNotes
    @Default(.clipboardEnabled) private var showsClipboard
    @Default(.timersEnabled) private var showsTimers
    @Default(.meetingNotices) private var meetingNotices
    @Default(.headphoneBatteryNotices) private var headphoneNotices
    @Default(.screenshotsOnShelf) private var showsScreenshots
    @Default(.agentProviderPreferences) private var preferences
    @Default(.agentProviderOrder) private var order
    @Default(.agentPinnedLimit) private var pinnedLimit

    @State private var search = ""
    @State private var showsOthers = false
    @State var codexBar: [CodexBarProvider] = []

    private var visibility: AgentVisibility {
        AgentVisibility(preferences: preferences, order: order, showsLimits: showsLimits, pinnedLimit: pinnedLimit)
    }

    private var listing: AgentProviderListing {
        AgentProviderListing(
            reported: board.reported,
            modules: AgentFeedModule.catalog.filter { $0.id != "approvals" && $0.id != "limits" }.map { module in
                let state = store.states[module.id]
                return .init(id: module.id, isInstalled: state?.installed == true, isUsable: state?.requirement == "ok")
            },
            codexBar: codexBar, visibility: visibility, now: .now
        )
    }

    var body: some View {
        Form {
            Section {
                NotchPreview(
                    items: SectionBarItem.items(
                        tabs: visibleTabs(
                            agentsEnabled: showsAgents, calendarEnabled: showsCalendar, shelfEnabled: showsShelf,
                            notesEnabled: showsNotes, timersEnabled: showsTimers, statsEnabled: showsStats
                        ),
                        hasMicrophone: showsMicrophone, hasSettings: hasSettingsButton
                    ),
                    showsMusic: coordinator.musicLiveActivityEnabled, showsAgents: showsAgents, showsCalendar: showsCalendar,
                    showsBattery: showsBattery
                )
            }
            Section("With the notch closed") {
                ForEach(NotchPart.closed(coordinator: coordinator), content: toggle)
            }
            Section("With the notch open") {
                ForEach(NotchPart.open(), content: toggle)
            }
            providers
        }
        .formStyle(.grouped)
        .navigationTitle("What to Show")
        .task {
            // Asked only while this page is open. It names providers, no accounts.
            await AgentFeedModuleStore.shared.reload()
            if let result = await XPCHelperClient.shared.runAgentFeedCommand("providers"), result.status == 0 {
                codexBar = CodexBarProvider.parse(result.output)
            }
        }
    }

    private func toggle(_ part: NotchPart) -> some View {
        Toggle(isOn: part.isOn) {
            Label {
                VStack(alignment: .leading, spacing: 1) {
                    Text(part.title)
                    if let detail = part.detail {
                        Text(detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } icon: {
                Image(systemName: part.symbol)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 22)
            }
            .padding(.leading, part.isIndented ? 26 : 0)
        }
        .disabled(!part.isEnabled)
    }

    // MARK: - Agents and limits

    @ViewBuilder
    private var providers: some View {
        let listing = listing
        Section {
            homeLimitPicker(listing)
            TextField("Search agents and providers", text: $search, prompt: Text("Search agents and providers"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
            ProviderColumns(name: Text("Provider").foregroundStyle(.secondary)) {
                Text("Activity")
            } limit: {
                Text("Limit")
            } notices: {
                Text("Notices")
            } trailing: {
                EmptyView()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)

            if search.trimmingCharacters(in: .whitespaces).isEmpty {
                ForEach(listing.found) { row($0, in: listing.found.map(\.id)) }
                DisclosureGroup("Everything else (\(listing.others.count))", isExpanded: $showsOthers) {
                    if showsOthers {
                        ForEach(listing.others) { row($0, in: []) }
                    }
                }
            } else {
                let matches = listing.matching(search)
                if matches.isEmpty {
                    Text("Nothing found").foregroundStyle(.secondary)
                }
                ForEach(matches) { row($0, in: []) }
            }
        } header: {
            Text("Agents and limits")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Activity comes from the modules in Catalog. Limits come from CodexBar: turn providers on and sign in there. Notices are what the closed notch shows by itself; permission requests always do.")
                HStack {
                    Button("Open CodexBar") { CodexBar.open() }
                    if !order.isEmpty {
                        Button("Reset Order") { order = [] }
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .disabled(!showsAgents)
    }

    private func homeLimitPicker(_ listing: AgentProviderListing) -> some View {
        let limits = board.reported.filter { visibility.wantsLimit(of: $0.id) }.flatMap(\.limits)
        return Picker("Limit shown first", selection: $pinnedLimit) {
            Text("The highest one").tag(String?.none)
            ForEach(limits) { limit in
                Text(verbatim: "\(AgentActivity.displayName(for: limit.source)) · \(AgentStyle.localizedLabel(limit.label))")
                    .tag(String?.some(limit.id))
            }
            if let pinnedLimit, !limits.contains(where: { $0.id == pinnedLimit }) {
                Text("The one you chose (no data)").tag(String?.some(pinnedLimit))
            }
        }
        .disabled(!showsLimits)
    }

    private func row(_ provider: AgentProviderRow, in ids: [String]) -> some View {
        ProviderColumns(
            name: HStack(spacing: 9) {
                AgentProviderMark(source: provider.id, size: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(provider.name).lineLimit(1)
                    statusText(provider.status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        ) {
            check("Show the activity of \(provider.name)", provider.canShowActivity, visibility.showsActivity(of: provider.id)) {
                set(provider.id, \.activity, $0)
            }
        } limit: {
            check("Show the limits of \(provider.name)", provider.canShowLimit && showsLimits, visibility.wantsLimit(of: provider.id), isPossible: provider.canShowLimit) {
                set(provider.id, \.limit, $0)
            }
        } notices: {
            check("Notices from \(provider.name)", true, visibility.notifies(about: provider.id)) {
                set(provider.id, \.notices, $0)
            }
        } trailing: {
            if !ids.isEmpty {
                VStack(spacing: 0) {
                    moveButton("chevron.up", "Move \(provider.name) up", provider.id, ids, -1)
                    moveButton("chevron.down", "Move \(provider.name) down", provider.id, ids, 1)
                }
            }
        }
    }

    @ViewBuilder
    private func check(
        _ label: LocalizedStringKey, _ isEnabled: Bool, _ value: Bool, isPossible: Bool? = nil, _ change: @escaping (Bool) -> Void
    ) -> some View {
        if isPossible ?? isEnabled {
            Toggle(isOn: Binding(get: { value }, set: change)) { Text(label) }
                .toggleStyle(.checkbox)
                .labelsHidden()
                .disabled(!isEnabled)
                .help(label)
                .accessibilityLabel(Text(label))
        } else {
            Text(verbatim: "–").foregroundStyle(.tertiary).accessibilityHidden(true)
        }
    }

    private func moveButton(_ symbol: String, _ label: LocalizedStringKey, _ id: String, _ ids: [String], _ offset: Int) -> some View {
        Button {
            order = AgentProviderListing.order(ids, moving: id, by: offset)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .frame(width: 20, height: 13)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(offset < 0 ? ids.first == id : ids.last == id)
        .help(label)
        .accessibilityLabel(Text(label))
    }

    private func set(_ id: String, _ field: WritableKeyPath<AgentProviderPreference, Bool?>, _ value: Bool) {
        var preference = preferences[id] ?? AgentProviderPreference()
        preference[keyPath: field] = value
        preferences[id] = preference
    }

    private func statusText(_ status: AgentProviderRow.Status) -> Text {
        switch status {
        case .limitUpdated(let date): Text("Limit read \(AgentStyle.span(Date.now.timeIntervalSince(date))) ago")
        case .limitIsOld(let date): Text("Old limit, from \(AgentStyle.span(Date.now.timeIntervalSince(date))) ago. Refresh it in CodexBar")
        case .activityOnly: Text("Activity only")
        case .moduleAvailable: Text("Install its module in Catalog")
        case .waitingForCodexBar: Text("On in CodexBar, without numbers yet")
        case .notSetUp: Text("Not set up")
        }
    }
}

/// Keeps the header and the rows in the same columns.
private struct ProviderColumns<Name: View, Activity: View, Limit: View, Notices: View, Trailing: View>: View {
    let name: Name
    @ViewBuilder let activity: Activity
    @ViewBuilder let limit: Limit
    @ViewBuilder let notices: Notices
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 0) {
            name.frame(maxWidth: .infinity, alignment: .leading)
            activity.frame(width: 60)
            limit.frame(width: 60)
            notices.frame(width: 60)
            HStack(spacing: 0) { trailing }.frame(width: 24, alignment: .trailing)
        }
    }
}

/// A small drawing of the open notch with what is on. Not a live view.
struct NotchPreview: View {
    /// The sections and buttons of the bar.
    let items: [SectionBarItem]
    let showsMusic: Bool
    let showsAgents: Bool
    let showsCalendar: Bool
    let showsBattery: Bool

    var body: some View {
        VStack(spacing: 6) {
            VStack(spacing: 0) {
                HStack {
                    Text("Home")
                    Spacer()
                    if showsBattery { Image(systemName: "battery.75percent").font(.system(size: 10)) }
                }
                .font(.system(size: 8, weight: .semibold))
                .frame(height: 18)
                HStack(spacing: 9) {
                    RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.16)).frame(width: 40, height: 40)
                        .overlay { Image(systemName: showsMusic ? "music.note" : "calendar").font(.system(size: 15)).foregroundStyle(.white) }
                    VStack(alignment: .leading, spacing: 6) {
                        line(70, 0.9)
                        line(44, 0.4)
                        if showsMusic {
                            HStack(spacing: 7) {
                                ForEach(["backward.fill", "pause.fill", "forward.fill"], id: \.self) { Image(systemName: $0) }
                                Capsule().fill(.white.opacity(0.25)).frame(height: 2)
                            }
                            .font(.system(size: 8))
                            .foregroundStyle(.white)
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                if showsAgents || showsCalendar {
                    HStack(spacing: 5) {
                        if showsAgents {
                            Circle().fill(AgentTint.waiting.color).frame(width: 4, height: 4)
                            line(52, 0.8)
                        }
                        Spacer()
                        if showsCalendar { line(60, 0.4) }
                    }
                    .frame(height: 15)
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.12)).frame(height: 0.5) }
                }
            }
            .padding(.horizontal, 13)
            .padding(.bottom, 2)
            .frame(width: 236, height: 96)
            .background(.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 15, bottomTrailingRadius: 15))

            HStack(spacing: 1) { ForEach(items, content: button) }
            .padding(2)
            .background(.black.opacity(0.82), in: Capsule())
        }
        .foregroundStyle(.white.opacity(0.6))
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of the open notch")
    }

    private func button(_ item: SectionBarItem) -> some View {
        let isSelected = item == items.first
        return Image(systemName: item.symbol)
            .font(.system(size: 8, weight: .medium))
            .foregroundStyle(.white.opacity(isSelected ? 1 : 0.65))
            .frame(width: 21, height: 15)
            .background(.white.opacity(isSelected ? 0.18 : 0), in: Capsule())
    }

    private func line(_ width: CGFloat, _ opacity: Double) -> some View {
        Capsule().fill(.white.opacity(opacity)).frame(width: width, height: 4)
    }
}
