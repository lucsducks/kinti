//
//  SectionHeader.swift
//  boringNotch
//
//  Created by Harsh Vardhan  Goswami  on 04/08/24.
//
//  Beside the hardware's notch, while it is open: the name of the section on
//  one side and one thing to do on the other.
//

import Defaults
import SwiftUI

struct SectionHeader: View {
    @EnvironmentObject var vm: BoringViewModel
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @ObservedObject private var clipboard = ClipboardManager.shared
    @Default(.showOpenNotchOSD) private var showsOSD
    @Default(.clipboardEnabled) private var hasClipboard
    let section: NotchViews

    static func title(of section: NotchViews) -> LocalizedStringKey {
        switch section {
        case .home: "Home"
        case .agents: "Agents"
        case .today: "Today"
        case .shelf: "Shelf"
        case .notes: "Notes"
        case .timer: "Timers"
        case .stats: "Stats"
        }
    }

    var body: some View {
        HeaderStrip {
            HStack(spacing: 6) {
                Text(section == .notes && hasClipboard && clipboard.isShown ? "Clipboard" : Self.title(of: section))
                    .accessibilityAddTraits(.isHeader)
                if section == .agents { AgentWakeBadge() }
            }
        } trailing: {
            if showsOSD, coordinator.shouldShowSneakPeek(on: vm.screenUUID), isOSD(coordinator.sneakPeekState(for: vm.screenUUID).type) {
                OpenNotchOSD(
                    type: coordinator.binding(for: vm.screenUUID).type,
                    value: coordinator.binding(for: vm.screenUUID).value,
                    icon: coordinator.binding(for: vm.screenUUID).icon,
                    accent: coordinator.binding(for: vm.screenUUID).accent
                )
                .transition(.opacity)
            } else {
                action
            }
        }
    }

    @ViewBuilder
    private var action: some View {
        switch section {
        case .home: HomeHeaderAction()
        case .agents: AgentsHeaderAction()
        case .today: TodayHeaderAction()
        case .shelf: ShelfHeaderAction()
        case .notes: NotesHeaderAction()
        case .timer: TimersHeaderAction()
        case .stats:
            HeaderButton("Details", help: "Open Activity Monitor") { SystemStatsView.openActivityMonitor() }
        }
    }

    private func isOSD(_ type: SneakContentType) -> Bool {
        switch type {
        case .volume, .brightness, .backlight, .mic: true
        default: false
        }
    }
}

/// Two short things with the hardware's notch between them.
struct HeaderStrip<Leading: View, Trailing: View>: View {
    @EnvironmentObject private var vm: BoringViewModel
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 0) {
            leading
                .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear
                .frame(width: max(0, vm.closedNotchSize.width - 4))
            trailing
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(AgentStyle.secondaryText)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }
}

/// What can be done, as a word.
struct HeaderButton: View {
    let title: Text
    let help: LocalizedStringKey?
    let action: () -> Void
    @State private var isHovering = false

    init(_ title: LocalizedStringKey, help: LocalizedStringKey? = nil, action: @escaping () -> Void) {
        self.init(Text(title), help: help, action: action)
    }

    init(_ title: Text, help: LocalizedStringKey? = nil, action: @escaping () -> Void) {
        self.title = title
        self.help = help
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            title
                .foregroundStyle(isHovering ? .white : AgentStyle.secondaryText)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(help.map { Text($0) } ?? title)
    }
}

// MARK: - One for each section

private struct HomeHeaderAction: View {
    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject private var battery = BatteryStatusViewModel.shared
    @Default(.showMirror) private var hasMirror
    @Default(.showBatteryIndicator) private var showsBattery

    var body: some View {
        HStack(spacing: 6) {
            if hasMirror {
                Button { vm.toggleCameraPreview() } label: {
                    Image(systemName: vm.camera.isSessionRunning ? "xmark" : "web.camera")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(AgentStyle.secondaryText)
                        .frame(width: 22, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Mirror")
                .accessibilityLabel("Mirror")
            }
            if showsBattery {
                BoringBatteryView(
                    batteryWidth: 24,
                    isCharging: battery.isCharging,
                    isInLowPowerMode: battery.isInLowPowerMode,
                    isPluggedIn: battery.isPluggedIn,
                    levelBattery: battery.levelBattery,
                    maxCapacity: battery.maxCapacity,
                    timeToFullCharge: battery.timeToFullCharge,
                    timeToDischarge: battery.timeToDischarge,
                    maxAdapterWatts: battery.maxAdapterWatts,
                    isForNotification: false
                )
            }
        }
    }
}

private struct AgentsHeaderAction: View {
    @ObservedObject private var coordinator = BoringViewCoordinator.shared
    @ObservedObject private var monitor = AgentActivityFeedMonitor.shared
    @ObservedObject private var board = AgentActivityFeedMonitor.shared.board
    @Default(.agentLimitsVisible) private var showsLimits

    var body: some View {
        let hidesSomething = AgentShortList.hidesSomething(
            activities: board.activities.count, limits: showsLimits ? monitor.quotas.count : 0, balances: showsLimits ? monitor.balances.count : 0
        )
        if coordinator.showsWholeSection {
            HeaderButton("Show less") { toggle() }
        } else if hidesSomething {
            HeaderButton("See all", help: "Show all agents") { toggle() }
        }
    }

    private func toggle() {
        withAnimation(NotchMotion.quick) { coordinator.showsWholeSection.toggle() }
    }
}

private struct TodayHeaderAction: View {
    @ObservedObject private var agenda = DayAgenda.shared

    var body: some View {
        let isToday = Calendar.current.isDateInToday(agenda.day)
        HeaderButton(
            Text(verbatim: agenda.day.formatted(.dateTime.weekday(.abbreviated).day())),
            help: isToday ? "Open Calendar" : "Back to today"
        ) {
            if isToday { DayAgenda.openCalendar() } else { withAnimation(NotchMotion.quick) { agenda.day = .now } }
        }
    }
}

private struct ShelfHeaderAction: View {
    @ObservedObject private var coordinator = BoringViewCoordinator.shared
    @ObservedObject private var shelf = ShelfStateViewModel.shared

    var body: some View {
        if !shelf.isEmpty, !coordinator.showsWholeSection {
            HeaderButton("Empty", help: "Empty shelf") {
                withAnimation(NotchMotion.quick) { coordinator.showsWholeSection = true }
            }
            .accessibilityLabel("Empty shelf")
        }
    }
}

private struct NotesHeaderAction: View {
    @ObservedObject private var store = NotesStore.shared
    @ObservedObject private var clipboard = ClipboardManager.shared
    @Default(.clipboardEnabled) private var hasClipboard

    var body: some View {
        if store.deleted != nil {
            HeaderButton("Undo", help: "Bring the note back") { withAnimation(NotchMotion.quick) { store.undoDelete() } }
        } else if hasClipboard {
            HeaderButton(clipboard.isShown ? "Notes" : "Clipboard") {
                withAnimation(NotchMotion.quick) { clipboard.isShown.toggle() }
            }
        }
    }
}

private struct TimersHeaderAction: View {
    @Default(.quickNotesEnabled) private var hasNotes

    var body: some View {
        if hasNotes {
            HeaderButton("Notes") { withAnimation(NotchMotion.change) { BoringViewCoordinator.shared.currentView = .notes } }
        }
    }
}
