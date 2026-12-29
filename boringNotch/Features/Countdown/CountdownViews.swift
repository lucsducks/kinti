//
//  CountdownViews.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  The time left, in the closed notch, in the bubble and in the open notch,
//  and the card for when it is over.
//

import Defaults
import KeyboardShortcuts
import SwiftUI

/// Counts down once per second, on the second, and only while on screen.
struct CountdownClock: View {
    let countdown: Countdown

    var body: some View {
        if let end = countdown.end {
            // In step with the end, so that it reads 0:00 right when it rings.
            let left = end.timeIntervalSinceNow.rounded(.up)
            TimelineView(.periodic(from: end.addingTimeInterval(-left - 1), by: 1)) { context in
                text(end.timeIntervalSince(context.date))
            }
        } else {
            text(countdown.remaining(at: .now))
        }
    }

    private func text(_ remaining: TimeInterval) -> some View {
        Text(verbatim: Countdown.clock(remaining))
            .monospacedDigit()
            .lineLimit(1)
    }
}

extension Countdown {
    static let tint = AgentTint.waiting.color

    var tint: Color { isPaused ? AgentStyle.secondaryText : Self.tint }

    /// For VoiceOver, which should not hear every second.
    var spokenState: String {
        let left = Duration.seconds(remaining(at: .now)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide, maximumUnitCount: 2))
        return isPaused ? String(localized: "\(name), paused, \(left) left") : String(localized: "\(name), \(left) left")
    }

    func hasHours(at now: Date = .now) -> Bool { remaining(at: now) >= 3_600 }

    /// How far the pill reaches out beside the notch.
    var pillSideWidth: CGFloat { hasHours() ? 62 : 50 }
    var bubbleWidth: CGFloat { hasHours() ? 80 : 64 }
}

/// In the closed notch, when nothing else is there.
struct CountdownLiveActivity: View {
    @EnvironmentObject private var vm: BoringViewModel
    @Environment(\.closedNotchMinimumWidth) private var minimumWidth
    let countdown: Countdown

    var body: some View {
        let iconSize = AgentPillMetrics.iconSize(notchHeight: vm.effectiveClosedNotchHeight)
        NotchPill(
            metrics: AgentPillMetrics(
                closedNotchWidth: vm.closedNotchSize.width, minimumWidth: minimumWidth, sideWidth: countdown.pillSideWidth
            ),
            height: vm.effectiveClosedNotchHeight
        ) {
            Image(systemName: countdown.symbol)
                .font(.system(size: iconSize, weight: .semibold))
        } right: {
            CountdownClock(countdown: countdown)
                .font(.system(size: min(iconSize, 12), weight: .semibold))
        }
        .foregroundStyle(countdown.tint)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(countdown.spokenState)
        .help(countdown.name)
    }
}

struct CountdownBubble: View {
    let countdown: Countdown

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: countdown.symbol)
                .font(.system(size: 10.5, weight: .semibold))
            CountdownClock(countdown: countdown)
                .font(.system(size: 12, weight: .semibold))
        }
        .minimumScaleFactor(0.8)
        .foregroundStyle(countdown.tint)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(countdown.spokenState)
        .accessibilityAddTraits(.isButton)
        .help(countdown.name)
    }
}

// MARK: - Over

struct RingingCard: View {
    @ObservedObject private var coordinator = BoringViewCoordinator.shared
    let ringing: CountdownCenter.Ringing

    private var title: String {
        let countdown = ringing.countdown
        if let title = countdown.title, !coordinator.isScreenLocked { return title }
        return countdown.kind == .timer ? String(localized: "Time is up") : countdown.name
    }

    private func detail(now: Date) -> String {
        let time = Countdown.time(ringing.end, now: now)
        let minutes = Int(now.timeIntervalSince(ringing.end) / 60)
        guard ringing.isLate || minutes > 0 else {
            return "\(Countdown.name(of: ringing.countdown.kind)) · \(time)"
        }
        // The time it should have rung, not the time it did.
        return String(localized: "\(time) · \(AgentStyle.age(since: ringing.end, now: now)) ago", comment: "A timer that is over: when it ended, and how long ago that is")
    }

    var body: some View {
        TimelineView(.periodic(from: ringing.end, by: 60)) { _ in
            NotchCardRow(tint: Countdown.tint, title: title, detail: detail(now: .now)) {
                Button("+5 min") { CountdownCenter.shared.snooze(ringing.countdown.id) }
                    .buttonStyle(NotchButtonStyle())
                    .accessibilityLabel("Five more minutes")
                Button("Stop") { CountdownCenter.shared.cancel(ringing.countdown.id) }
                    .buttonStyle(NotchButtonStyle(isProminent: true))
            }
        }
        .accessibilityAction(.escape) { CountdownCenter.shared.cancel(ringing.countdown.id) }
        .onAppear { NotchAnnouncement.post("\(title), \(detail(now: .now))") }
    }
}

// MARK: - Open notch

/// Starts timers and lists those that run.
struct TimerPanel: View {
    static let presets = [5, 15, 25]
    static let visibleRows = 3

    @ObservedObject private var center = CountdownCenter.shared
    @Default(.customTimerMinutes) private var customMinutes
    @Default(.quickNotesEnabled) private var quickNotesEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("New timer")
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if quickNotesEnabled, let shortcut = KeyboardShortcuts.getShortcut(for: .quickNote) {
                    Text("Or press \(shortcut.description) and write “alarm at 3 pm”")
                }
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(AgentStyle.secondaryText)
            .lineLimit(1)
            .frame(height: 15)
            .padding(.bottom, 6)
            .notchEntrance()

            HStack(spacing: 8) {
                ForEach(Self.presets, id: \.self) { minutes in
                    Button("\(minutes) min") { center.startTimer(minutes: minutes) }
                        .buttonStyle(NotchButtonStyle())
                        .accessibilityLabel("Start a timer of \(minutes) minutes")
                }
                Spacer(minLength: 8)
                step("minus", by: -1, label: "Less time")
                Text("\(customMinutes) min")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(width: 58)
                step("plus", by: 1, label: "More time")
                Button("Start") { center.startTimer(minutes: customMinutes) }
                    .buttonStyle(NotchButtonStyle(isProminent: true))
                    .accessibilityLabel("Start a timer of \(customMinutes) minutes")
            }
            .notchEntrance(step: 1)

            if !center.countdowns.isEmpty {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(center.countdowns) { CountdownRow(countdown: $0) }
                    }
                }
                .scrollIndicators(.never)
                .padding(.top, 8)
                .notchEntrance(step: 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func step(_ symbol: String, by direction: Int, label: LocalizedStringKey) -> some View {
        Button {
            customMinutes = Self.step(customMinutes, by: direction)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 26, height: 26)
                .background(.white.opacity(0.12), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .foregroundStyle(.white)
        .accessibilityLabel(label)
        .help(label)
    }

    /// Single minutes at first, then five at a time, up to three hours.
    static func step(_ minutes: Int, by direction: Int) -> Int {
        let next: Int
        if direction > 0 {
            next = minutes < 10 ? minutes + 1 : (minutes / 5 + 1) * 5
        } else {
            next = minutes <= 10 ? minutes - 1 : ((minutes + 4) / 5 - 1) * 5
        }
        return min(max(next, 1), 180)
    }
}

/// One running timer or alarm, with what can be done about it.
struct CountdownRow: View {
    static let height: CGFloat = 25

    let countdown: Countdown

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: countdown.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(countdown.tint)
                .frame(width: 16)
            Text(countdown.name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
            Spacer(minLength: 6)
            Group {
                if let end = countdown.end {
                    Text(verbatim: Countdown.time(end))
                } else {
                    Text("Paused")
                }
            }
            .font(.system(size: 11).monospacedDigit())
            .foregroundStyle(AgentStyle.secondaryText)
            CountdownClock(countdown: countdown)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(countdown.tint)
                .frame(minWidth: 58, alignment: .trailing)
            // Alarms leave the place empty, so that the times stay in line.
            if countdown.kind != .timer {
                Color.clear.frame(width: 22, height: 1)
            } else {
                if countdown.isPaused {
                    NotchIconButton(symbol: "play.fill", label: "Resume") { CountdownCenter.shared.resume(countdown.id) }
                } else {
                    NotchIconButton(symbol: "pause.fill", label: "Pause") { CountdownCenter.shared.pause(countdown.id) }
                }
            }
            NotchIconButton(symbol: "xmark", label: "Cancel") { CountdownCenter.shared.cancel(countdown.id) }
        }
        .lineLimit(1)
        .frame(height: Self.height)
        .accessibilityElement(children: .contain)
    }
}

/// A small round button in a row.
struct NotchIconButton: View {
    let symbol: String
    let label: LocalizedStringKey
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white.opacity(isHovering ? 1 : 0.75))
                .frame(width: 22, height: 22)
                .background(.white.opacity(isHovering ? 0.2 : 0.1), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}
