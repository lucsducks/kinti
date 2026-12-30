//
//  MeetingNotifier.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Announces meetings with a link shortly before they start. Reads the
//  calendars chosen in Settings, and only if access was granted before: it
//  never asks. Between two looks at the calendar a single timer waits.
//

import AppKit
import Combine
import Defaults
import EventKit

@MainActor
final class MeetingNotifier: ObservableObject {
    static let shared = MeetingNotifier(fetch: { from, to in
        await CalendarManager.shared.eventsWithoutAsking(from: from, to: to)
    })

    /// What is under the notch now.
    @Published private(set) var current: MeetingNotice?

    /// The next one, while it is close. Its line closes beside the notch.
    @Published private(set) var upcoming: MeetingNotice?
    /// How long before the start it is close.
    nonisolated static let approach: TimeInterval = 10 * 60
    /// It stays this long after the start.
    private static let grace: TimeInterval = 60

    /// How long it stays when nobody touches it.
    static let displayDuration: Duration = .seconds(20)
    /// The calendar is read again after this, even if nothing changed.
    private static let longestWait: TimeInterval = 12 * 3_600

    private let fetch: (Date, Date) async -> [EventModel]
    private let now: () -> Date
    private var queue: [MeetingNotice] = []
    private let timer = WallClockTimer()
    private let upcomingTimer = WallClockTimer()
    private var candidates: [MeetingNotice] = []
    private var foldTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private(set) var nextLook: Date?

    init(fetch: @escaping (Date, Date) async -> [EventModel], now: @escaping () -> Date = { .now }) {
        self.fetch = fetch
        self.now = now
    }

    // MARK: Lifecycle

    /// Runs for as long as the app does, but does nothing while it is off.
    func followSettings() {
        guard cancellables.isEmpty else { return }
        Publishers.MergeMany(
            Defaults.publisher(.meetingNotices).map { _ in () }.eraseToAnyPublisher(),
            Defaults.publisher(.meetingNoticeLeadMinutes, options: []).map { _ in () }.eraseToAnyPublisher(),
            Defaults.publisher(.calendarSelectionState, options: []).map { _ in () }.eraseToAnyPublisher(),
            // These come in bursts while calendars synchronize.
            NotificationCenter.default.publisher(for: .EKEventStoreChanged)
                .debounce(for: .seconds(3), scheduler: DispatchQueue.main).map { _ in () }.eraseToAnyPublisher(),
            NotificationCenter.default.publisher(for: .NSSystemClockDidChange).map { _ in () }.eraseToAnyPublisher(),
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification).map { _ in () }.eraseToAnyPublisher()
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in
            MainActor.assumeIsolated { self?.refreshSoon() }
        }
        .store(in: &cancellables)
    }

    func stop() {
        cancellables.removeAll()
        refreshTask?.cancel()
        timer.cancel()
        nextLook = nil
        follow([])
    }

    private func refreshSoon() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in await self?.refresh() }
    }

    func refresh() async {
        guard Defaults[.meetingNotices] else {
            timer.cancel()
            nextLook = nil
            queue = []
            dismiss()
            follow([])
            return
        }
        let date = now()
        let events = await fetch(date.addingTimeInterval(-MeetingNoticePlan.lateLimit), date.addingTimeInterval(MeetingNoticePlan.horizon))
        guard !Task.isCancelled else { return }
        follow(events)
        let plan = MeetingNoticePlan(
            events: events,
            lead: Double(Defaults[.meetingNoticeLeadMinutes]) * 60,
            announced: Set(Defaults[.announcedMeetings].keys)
        )
        let due = plan.due(at: date)
        if !due.isEmpty {
            // Written down before it is shown, so that not even a crash brings it back.
            let dayAgo = date.addingTimeInterval(-24 * 3_600).timeIntervalSince1970
            Defaults[.announcedMeetings] = Defaults[.announcedMeetings].filter { $0.value > dayAgo }
                .merging(plan.dueKeys(at: date).mapValues(\.timeIntervalSince1970)) { _, new in new }
            queue.append(contentsOf: due)
            showNext()
        }
        let next = min(plan.nextDate(after: date) ?? .distantFuture, date.addingTimeInterval(Self.longestWait))
        nextLook = next
        timer.schedule(at: next) { [weak self] in self?.refreshSoon() }
    }

    // MARK: Coming up

    private func follow(_ events: [EventModel]) {
        candidates = events.filter(MeetingNoticePlan.isCandidate)
            .compactMap { event in event.meetingLink.map { MeetingNotice(event, link: $0) } }
            .sorted { $0.start < $1.start }
        updateUpcoming()
    }

    private func updateUpcoming() {
        let date = now()
        let next = candidates.first { $0.start.addingTimeInterval(Self.grace) > date }
        let close = next.flatMap { $0.start.addingTimeInterval(-Self.approach) <= date ? $0 : nil }
        if close != upcoming { upcoming = close }
        guard let next else {
            upcomingTimer.cancel()
            return
        }
        let moment = next.start.addingTimeInterval(close == nil ? -Self.approach : Self.grace)
        upcomingTimer.schedule(at: moment) { [weak self] in self?.updateUpcoming() }
    }

    // MARK: Showing

    private func showNext() {
        guard current == nil, !queue.isEmpty else { return }
        current = queue.removeFirst()
        resume()
    }

    /// While the pointer is on it.
    func hold() {
        foldTask?.cancel()
    }

    func resume() {
        foldTask?.cancel()
        guard current != nil else { return }
        foldTask = Task { [weak self] in
            try? await Task.sleep(for: Self.displayDuration)
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    func dismiss() {
        foldTask?.cancel()
        guard current != nil else { return }
        current = nil
        guard !queue.isEmpty else { return }
        // Fold first, so that the next one is seen to be another one.
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            self?.showNext()
        }
    }

    func join(_ notice: MeetingNotice) {
        NSWorkspace.shared.open(notice.link.url)
        dismiss()
    }

    #if DEBUG
    /// For pictures of made-up data.
    func present(_ notice: MeetingNotice?) {
        current = notice
    }

    func presentUpcoming(_ notice: MeetingNotice?) {
        upcoming = notice
    }
    #endif
}
