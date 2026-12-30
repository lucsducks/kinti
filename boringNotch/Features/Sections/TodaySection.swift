//
//  TodaySection.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  The agenda in the open notch: what comes next with its button to join, and
//  the rest of the day below. With the week view, the week on top of the day.
//

import Defaults
import EventKit
import SwiftUI

struct TodaySection: View {
    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject private var agenda = DayAgenda.shared
    @ObservedObject private var manager = CalendarManager.shared
    @ObservedObject private var coordinator = BoringViewCoordinator.shared
    @Default(.calendarWeekView) private var showsWeek
    @Default(.hideAllDayEvents) private var hidesAllDay
    @Default(.hideCompletedReminders) private var hidesCompleted
    @Default(.autoScrollToNextEvent) private var startsAtNext

    var body: some View {
        Group {
            if coordinator.isScreenLocked {
                NotesEmptyState(title: "Hidden while the Mac is locked")
            } else {
                AgentClock { content(now: $0) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Scrolling the day must not count as the gesture that closes the notch.
        .onHover { vm.isHoveringCalendar = $0 }
        .onDisappear { vm.isHoveringCalendar = false }
        .task { await agenda.showToday() }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        let events = DayAgenda.visible(manager.events)
        let isToday = Calendar.current.isDateInToday(agenda.day)
        let ordered = startsAtNext && isToday ? DayAgenda.order(events, at: now) : events
        if events.isEmpty, !DayAgenda.hasAccess {
            CalendarAccessHint()
        } else if showsWeek {
            VStack(spacing: 4) {
                WeekStripPicker(selectedDate: $agenda.day)
                    .notchEntrance()
                if ordered.isEmpty {
                    NotesEmptyState(title: isToday ? "No events today" : "No events")
                } else {
                    list(ordered, now: now)
                }
            }
        } else {
            let main = isToday ? DayAgenda.next(in: events, at: now) : nil
            let others = ordered.filter { $0.id != main?.id }
            VStack(spacing: 4) {
                if let main { NextEventCard(event: main, now: now).padding(.top, 6).notchEntrance() }
                if !others.isEmpty {
                    list(others, now: now)
                } else if main == nil {
                    NotesEmptyState(title: isToday ? "No events today" : "No events")
                }
            }
        }
    }

    private func list(_ events: [EventModel], now: Date) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(events) { DayEventRow(event: $0, now: now) }
            }
        }
        .scrollIndicators(.never)
        .notchEntrance(step: 1)
    }
}

/// The event to go to, large, with its button.
struct NextEventCard: View {
    let event: EventModel
    let now: Date
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: event.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Text(verbatim: DayAgenda.time(of: event, now: now))
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(AgentStyle.secondaryText)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            JoinButton(event: event)
        }
        .padding(.horizontal, 14)
        .frame(height: 58)
        .background(.white.opacity(isHovering ? 0.12 : 0.08), in: RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle())
        .onTapGesture { DayAgenda.open(event) }
        .onHover { isHovering = $0 }
        .modifier(EventMenu(event: event))
    }
}

struct JoinButton: View {
    let event: EventModel

    var body: some View {
        if let link = event.meetingLink {
            Button("Join") { NSWorkspace.shared.open(link.url) }
                .buttonStyle(NotchButtonStyle(isProminent: true))
                .accessibilityLabel("Join \(link.provider.displayName) meeting")
        }
    }
}

/// One line of the day.
struct DayEventRow: View {
    static let height: CGFloat = 32

    let event: EventModel
    let now: Date
    @Default(.showFullEventTitles) private var showsFullTitle
    @State private var isHovering = false

    private var isCompleted: Bool { event.type == .reminder(completed: true) }
    private var isOver: Bool { event.type.isReminder ? isCompleted : event.end <= now }

    var body: some View {
        HStack(spacing: 9) {
            if event.type.isReminder {
                ReminderToggle(
                    isOn: Binding(
                        get: { isCompleted },
                        set: { completed in
                            Task { await CalendarManager.shared.setReminderCompleted(reminderID: event.id, completed: completed) }
                        }
                    ),
                    color: .white.opacity(0.7)
                )
            }
            Text(verbatim: event.title)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(showsFullTitle ? nil : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if event.meetingLink != nil, !isOver {
                Image(systemName: "video.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(isHovering ? 1 : 0.6))
                    .accessibilityLabel("Has a link to join")
            }
            Text(verbatim: event.isAllDay ? String(localized: "All-day") : event.start.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 13).monospacedDigit())
                .foregroundStyle(AgentStyle.secondaryText)
                .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, showsFullTitle ? 6 : 0)
        .frame(minHeight: Self.height)
        .opacity(isOver ? 0.55 : 1)
        .background(.white.opacity(isHovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 9))
        .contentShape(Rectangle())
        .onTapGesture { DayAgenda.open(event) }
        .onHover { isHovering = $0 }
        .modifier(EventMenu(event: event))
        .help(Text(verbatim: "\(event.title)\n\(DayAgenda.time(of: event, now: now))"))
        .accessibilityElement(children: .contain)
    }
}

private struct EventMenu: ViewModifier {
    let event: EventModel

    func body(content: Content) -> some View {
        content
            .contextMenu {
                if let url = event.calendarAppURL() {
                    Button("Open in Calendar") { NSWorkspace.shared.open(url) }
                }
                if let link = event.meetingLink {
                    Button("Copy Meeting Link") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(link.url.absoluteString, forType: .string)
                    }
                }
            }
            .accessibilityAction(named: "Open") { DayAgenda.open(event) }
    }
}

private struct CalendarAccessHint: View {
    var body: some View {
        VStack(spacing: 10) {
            Text("Kinti cannot see your calendar")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
            if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
                Button("Allow Access") { Task { await CalendarManager.shared.checkCalendarAuthorization() } }
                    .buttonStyle(NotchButtonStyle(isProminent: true))
            } else {
                Button("Open System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(NotchButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .notchEntrance()
    }
}
