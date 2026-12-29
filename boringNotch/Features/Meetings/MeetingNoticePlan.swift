//
//  MeetingNoticePlan.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Which meetings to announce, and when. No clock and no calendar in here.
//

import Foundation

struct MeetingNotice: Equatable, Identifiable {
    /// The same event at another time is announced again.
    let id: String
    let title: String
    let start: Date
    let link: MeetingLink

    init(_ event: EventModel, link: MeetingLink) {
        id = MeetingNoticePlan.key(for: event)
        title = event.title
        start = event.start
        self.link = link
    }

    /// "in 2 min", "now", "started 1 min ago".
    func timing(now: Date) -> String {
        let seconds = start.timeIntervalSince(now)
        if seconds > 20 {
            return String(localized: "in \(Int((seconds / 60).rounded(.up))) min", comment: "When a meeting starts")
        }
        if seconds > -60 { return String(localized: "starts now", comment: "When a meeting starts") }
        return String(localized: "started \(Int(-seconds / 60)) min ago", comment: "When a meeting started")
    }
}

struct MeetingNoticePlan {
    /// A meeting that started this long ago is still worth joining, for
    /// instance when the Mac was asleep.
    static let lateLimit: TimeInterval = 3 * 60
    /// How far ahead the calendar is read.
    static let horizon: TimeInterval = 24 * 3_600

    let events: [EventModel]
    /// How long before the start.
    let lead: TimeInterval
    /// Announced already, by `key(for:)`.
    let announced: Set<String>

    static func key(for event: EventModel) -> String { "\(event.id)@\(Int(event.start.timeIntervalSince1970))" }

    static func isCandidate(_ event: EventModel) -> Bool {
        guard event.meetingLink != nil, !event.isAllDay, case .event(let attendance) = event.type else { return false }
        return attendance != .declined
    }

    private func pending(at now: Date) -> [EventModel] {
        events
            .filter { Self.isCandidate($0) && !announced.contains(Self.key(for: $0)) && $0.start.addingTimeInterval(Self.lateLimit) > now }
            .sorted { $0.start < $1.start }
    }

    /// To announce now, the earliest first. The same call in two calendars
    /// counts once.
    func due(at now: Date) -> [MeetingNotice] {
        var seen = Set<String>()
        return pending(at: now)
            .filter { $0.start.addingTimeInterval(-lead) <= now }
            .compactMap { event in
                guard let link = event.meetingLink,
                      seen.insert("\(link.url.absoluteString)@\(event.start.timeIntervalSince1970)").inserted
                else { return nil }
                return MeetingNotice(event, link: link)
            }
    }

    /// Everything due, including what `due` leaves out as a duplicate.
    func dueKeys(at now: Date) -> [String: Date] {
        let due = pending(at: now).filter { $0.start.addingTimeInterval(-lead) <= now }
        return Dictionary(due.map { (Self.key(for: $0), $0.start) }) { first, _ in first }
    }

    /// When the next one becomes due.
    func nextDate(after now: Date) -> Date? {
        pending(at: now).map { $0.start.addingTimeInterval(-lead) }.filter { $0 > now }.min()
    }
}
