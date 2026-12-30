//
//  Countdown.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import Foundation

/// A timer, an alarm or a reminder. It knows when it ends, not how much is
/// left, so neither sleep nor a restart makes it late.
struct Countdown: Codable, Equatable, Identifiable {
    enum Kind: String, Codable {
        /// Counts a length of time. Can be paused.
        case timer
        /// Goes off at a time of day.
        case alarm
        /// An alarm with something to remember.
        case reminder
    }

    enum State: Codable, Equatable {
        case running(end: Date)
        case paused(remaining: TimeInterval)
    }

    let id: UUID
    let kind: Kind
    let title: String?
    var state: State
    /// How long a timer was set for. Not known of those from before 1.3.
    var total: TimeInterval?

    init(id: UUID = UUID(), kind: Kind, title: String? = nil, end: Date, now: Date = .now) {
        self.id = id
        self.kind = kind
        self.title = title
        state = .running(end: end)
        total = kind == .timer ? end.timeIntervalSince(now) : nil
    }

    /// What the line along the notch is full with: the whole time of a timer,
    /// the last hour before an alarm.
    var length: TimeInterval { total ?? Self.announcedAhead }

    /// nil while paused.
    var end: Date? {
        if case .running(let end) = state { return end }
        return nil
    }

    var isPaused: Bool { end == nil }

    func remaining(at now: Date) -> TimeInterval {
        switch state {
        case .running(let end): max(0, end.timeIntervalSince(now))
        case .paused(let remaining): remaining
        }
    }

    func isDue(at now: Date) -> Bool {
        end.map { $0 <= now } ?? false
    }

    /// Alarms may be a day away. They only take a place in the closed notch
    /// for their last hour.
    static let announcedAhead: TimeInterval = 3_600

    func isPresent(at now: Date) -> Bool {
        guard !isDue(at: now) else { return false }
        return kind == .timer || remaining(at: now) <= Self.announcedAhead
    }

    var symbol: String {
        switch kind {
        case .timer: isPaused ? "pause.fill" : "timer"
        case .alarm: "alarm.fill"
        case .reminder: "bell.fill"
        }
    }

    /// "Timer", or what to remember.
    var name: String { title ?? Self.name(of: kind) }

    static func name(of kind: Kind) -> String {
        switch kind {
        case .timer: String(localized: "Timer")
        case .alarm: String(localized: "Alarm")
        case .reminder: String(localized: "Reminder")
        }
    }

    /// "4:59", "1:05:00". Rounded up: it says 0:00 when it is over, not a second earlier.
    static func clock(_ remaining: TimeInterval) -> String {
        // A little tolerance, for the display is redrawn right at the full second.
        let seconds = Int((max(0, remaining) - 0.05).rounded(.up))
        let hours = seconds / 3_600, minutes = seconds / 60 % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds % 60)
            : String(format: "%d:%02d", minutes, seconds % 60)
    }

    /// The time, and the day unless it is today.
    static func time(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return time }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return String(localized: "tomorrow \(time)", comment: "A time on the next day")
        }
        return "\(date.formatted(.dateTime.weekday(.abbreviated).day())) \(time)"
    }
}
