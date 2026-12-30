//
//  DayAgenda.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  What is next in the calendar, for the Home and Today sections. Looked up
//  when they come up; nothing runs while the notch is closed.
//

import AppKit
import Defaults
import EventKit

@MainActor
final class DayAgenda: ObservableObject {
    static let shared = DayAgenda()

    /// The one the Today section shows.
    @Published var day = Date.now {
        didSet {
            guard !Calendar.current.isDate(day, inSameDayAs: oldValue) else { return }
            Task { await loadDay() }
        }
    }
    /// The next event until the end of tomorrow.
    @Published private(set) var next: EventModel?
    /// Set by tests, which have no calendar.
    private var isFixed = false

    static var hasAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    /// The notch was opened.
    func refresh() async {
        guard !isFixed else { return }
        guard Defaults[.showCalendar] else {
            if next != nil { next = nil }
            return
        }
        let now = Date.now, calendar = Calendar.current
        let end = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)) ?? now
        let found = Self.next(in: await CalendarManager.shared.eventsWithoutAsking(from: now, to: end), at: now)
        if found != next { next = found }
    }

    /// The section came up: today again, and what is in it now.
    func showToday() async {
        guard !isFixed else { return }
        if Calendar.current.isDateInToday(day) { await loadDay() } else { day = .now }
    }

    private func loadDay() async {
        guard !isFixed else { return }
        await CalendarManager.shared.updateCurrentDate(day)
    }

    // MARK: Choosing

    /// How long after its start an event is still what comes next.
    static let grace: TimeInterval = 10 * 60

    /// What one still has to go to: no reminders, nothing that takes all day
    /// or was declined, and nothing that began a while ago.
    nonisolated static func next(in events: [EventModel], at now: Date) -> EventModel? {
        events
            .filter { event in
                guard case .event(let attendance) = event.type, attendance != .declined, !event.isAllDay else { return false }
                return event.end > now && event.start.addingTimeInterval(grace) > now
            }
            .min { $0.start < $1.start }
    }

    /// Without what Settings hides.
    static func visible(_ events: [EventModel]) -> [EventModel] {
        events.filter { event in
            if case .reminder(let isCompleted) = event.type, isCompleted, Defaults[.hideCompletedReminders] { return false }
            return !(event.isAllDay && Defaults[.hideAllDayEvents])
        }
    }

    /// The day in the order it matters: what goes on or comes, what takes all
    /// day, and what is over.
    nonisolated static func order(_ events: [EventModel], at now: Date) -> [EventModel] {
        func isOver(_ event: EventModel) -> Bool {
            if case .reminder(let isCompleted) = event.type { return isCompleted }
            return event.end <= now
        }
        let timed = events.filter { !$0.isAllDay }
        return timed.filter { !isOver($0) } + events.filter { $0.isAllDay && !isOver($0) }
            + timed.filter(isOver) + events.filter { $0.isAllDay && isOver($0) }
    }

    /// "1:44 · in 40 min", "9:00 – 9:30".
    static func time(of event: EventModel, now: Date) -> String {
        if event.isAllDay { return String(localized: "All-day") }
        let start = event.start.formatted(date: .omitted, time: .shortened)
        let wait = event.start.timeIntervalSince(now)
        if wait > 0, wait < 60 * 60 {
            return String(localized: "\(start) · in \(max(1, Int((wait / 60).rounded(.up)))) min", comment: "When an event starts: the time, and how many minutes are left")
        }
        if event.type.isReminder { return start }
        if wait <= 0, event.end > now { return String(localized: "Until \(event.end.formatted(date: .omitted, time: .shortened))") }
        return "\(start) – \(event.end.formatted(date: .omitted, time: .shortened))"
    }

    static func openCalendar() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    static func open(_ event: EventModel) {
        if let link = event.meetingLink, Defaults[.joinMeetingOnEventTap] {
            NSWorkspace.shared.open(link.url)
        } else if let url = event.calendarAppURL() {
            NSWorkspace.shared.open(url)
        }
    }

    #if DEBUG
    /// For pictures and tests of made-up data. nil goes back to the calendar.
    func replace(next: EventModel?, events: [EventModel]?) {
        isFixed = events != nil
        day = .now
        self.next = next
        CalendarManager.shared.events = events ?? []
    }
    #endif
}
