//
//  SectionBar.swift
//  boringNotch
//
//  Created by Hugo Persson on 2024-08-25.
//
//  The sections and Settings, as symbols in a small bar below the open notch.
//

import Defaults
import SwiftUI

struct TabModel: Identifiable, Equatable {
    // Keyed by view so a tab keeps its identity when the list is rebuilt.
    var id: NotchViews { view }
    let label: String
    let icon: String
    let view: NotchViews
}

/// Sections of the open notch. Optional ones only appear while their feature
/// is enabled in Settings.
func visibleTabs(
    agentsEnabled: Bool, calendarEnabled: Bool, shelfEnabled: Bool, notesEnabled: Bool, timersEnabled: Bool, statsEnabled: Bool
) -> [TabModel] {
    var result = [TabModel(label: "Home", icon: "house", view: .home)]
    if agentsEnabled { result.append(TabModel(label: "Agents", icon: "sparkles", view: .agents)) }
    if calendarEnabled { result.append(TabModel(label: "Today", icon: "calendar", view: .today)) }
    if shelfEnabled { result.append(TabModel(label: "Shelf", icon: "tray", view: .shelf)) }
    if notesEnabled {
        result.append(TabModel(label: "Notes", icon: "note.text", view: .notes))
    } else if timersEnabled {
        // With notes they are part of that section.
        result.append(TabModel(label: "Timers", icon: "timer", view: .timer))
    }
    if statsEnabled { result.append(TabModel(label: "Stats", icon: "cpu", view: .stats)) }
    return result
}

enum SectionBarItem: Identifiable, Equatable {
    case section(TabModel)
    case microphone
    case settings

    var id: String {
        switch self {
        case .section(let tab): "section-\(tab.view)"
        case .microphone: "microphone"
        case .settings: "settings"
        }
    }

    var symbol: String {
        switch self {
        case .section(let tab): tab.icon
        case .microphone: "mic"
        case .settings: "gearshape"
        }
    }

    /// Home on its own is no choice.
    static func items(tabs: [TabModel], hasMicrophone: Bool, hasSettings: Bool) -> [SectionBarItem] {
        (tabs.count > 1 ? tabs.map(SectionBarItem.section) : [])
            + (hasMicrophone ? [.microphone] : []) + (hasSettings ? [.settings] : [])
    }
}

struct SectionBar: View {
    @ObservedObject private var coordinator = BoringViewCoordinator.shared
    @ObservedObject private var agentFeed = AgentActivityFeedMonitor.shared
    @ObservedObject private var microphone = MicrophoneMute.shared
    @Namespace private var animation
    let items: [SectionBarItem]

    private var isAnyoneWaiting: Bool { !agentFeed.attentionActivities.isEmpty || !agentFeed.pendingApprovals.isEmpty }

    var body: some View {
        HStack(spacing: SectionBarMetrics.spacing) {
            ForEach(items) { item in
                switch item {
                case .section(let tab): section(tab)
                case .microphone:
                    SectionBarButton(
                        symbol: microphone.isMuted ? "mic.slash.fill" : item.symbol,
                        label: microphone.isMuted ? "Turn the microphone on" : "Mute the microphone", isBright: microphone.isMuted
                    ) { microphone.toggle() }
                case .settings:
                    SectionBarButton(symbol: item.symbol, label: "Settings") {
                        DispatchQueue.main.async { SettingsWindowController.shared.showWindow() }
                    }
                }
            }
        }
        .padding(SectionBarMetrics.padding)
        .background(.black.opacity(0.82), in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sections")
    }

    private func section(_ tab: TabModel) -> some View {
        // The timers are reached from the notes.
        let isSelected = tab.view == coordinator.currentView
            || (tab.view == .notes && coordinator.currentView == .timer)
        let isCalling = tab.view == .agents && isAnyoneWaiting
        return SectionBarButton(symbol: tab.icon, label: LocalizedStringKey(tab.label), isBright: isSelected) {
            withAnimation(NotchMotion.change) { coordinator.currentView = tab.view }
        }
        .background {
            if isSelected {
                Capsule()
                    .fill(.white.opacity(0.18))
                    .matchedGeometryEffect(id: "selected", in: animation)
            }
        }
        .overlay(alignment: .topTrailing) {
            if isCalling {
                Circle()
                    .fill(AgentTint.waiting.color)
                    .frame(width: 6, height: 6)
                    .padding(.top, 5)
                    .padding(.trailing, 8)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityValue(isCalling ? Text("Waiting for you") : Text(verbatim: ""))
    }
}

private struct SectionBarButton: View {
    let symbol: String
    let label: LocalizedStringKey
    var isBright = false
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(isBright || isHovering ? 1 : 0.65))
                .frame(width: SectionBarMetrics.buttonSize.width, height: SectionBarMetrics.buttonSize.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}
