//
//  CountdownCenter.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Keeps the timers and alarms, on disk as well, and rings when one is over.
//  Nothing ticks in here: a single timer waits for the next moment that
//  matters. Only a view on screen counts the seconds.
//

import AppKit
import Combine
import Defaults

@MainActor
final class CountdownCenter: ObservableObject {
    static let shared = CountdownCenter(file: .inContainer("countdowns.json"), sound: SystemCountdownSound())

    static let snooze: TimeInterval = 5 * 60
    /// Later than this, it was over while nobody could be told.
    private static let punctual: TimeInterval = 5

    struct Ringing: Equatable {
        let countdown: Countdown
        let end: Date
        /// It ended while the Mac slept or the app was closed.
        let isLate: Bool
    }

    /// The next to end first, paused ones last.
    @Published private(set) var countdowns: [Countdown] = []
    /// Over and not acknowledged, the earliest first.
    @Published private(set) var ringing: [Ringing] = []
    /// Moves on when a countdown gets its place in the closed notch.
    @Published private(set) var lastCheck = Date.now

    private let file: JSONFile<[Countdown]>
    private let sound: any CountdownSound
    private let now: () -> Date
    private let timer = WallClockTimer()
    private var cancellables = Set<AnyCancellable>()

    init(file: JSONFile<[Countdown]>, sound: any CountdownSound, now: @escaping () -> Date = { .now }) {
        self.file = file
        self.sound = sound
        self.now = now
    }

    var isWaiting: Bool { timer.isScheduled }

    /// For the closed notch: the running one that ends first, otherwise a paused one.
    var present: Countdown? {
        countdowns.first { $0.isPresent(at: max(lastCheck, now())) }
    }

    // MARK: Lifecycle

    func start() {
        guard cancellables.isEmpty else { return }
        do {
            countdowns = try file.load() ?? []
        } catch {
            Log.app.error("Could not read the timers: \(error.localizedDescription, privacy: .public)")
        }
        Publishers.MergeMany(
            NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification),
            NotificationCenter.default.publisher(for: .NSSystemClockDidChange)
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        .store(in: &cancellables)
        Defaults.publisher(.timersEnabled)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] change in
                MainActor.assumeIsolated { if !change.newValue { self?.cancelAll() } }
            }
            .store(in: &cancellables)
        check()
    }

    func stop() {
        cancellables.removeAll()
        timer.cancel()
        sound.stop()
    }

    // MARK: Changing

    @discardableResult
    func add(_ kind: Countdown.Kind, title: String? = nil, end: Date) -> Countdown {
        let countdown = Countdown(kind: kind, title: title, end: end, now: now())
        countdowns.append(countdown)
        changed()
        return countdown
    }

    func startTimer(minutes: Int) {
        add(.timer, end: now().addingTimeInterval(Double(minutes) * 60))
    }

    func pause(_ id: UUID) {
        update(id) { countdown in
            // Alarms are for a time of day; stopping the clock makes no sense.
            guard countdown.kind == .timer, !countdown.isPaused, !countdown.isDue(at: now()) else { return }
            countdown.state = .paused(remaining: countdown.remaining(at: now()))
        }
    }

    func resume(_ id: UUID) {
        update(id) { countdown in
            guard case .paused(let remaining) = countdown.state else { return }
            countdown.state = .running(end: now().addingTimeInterval(remaining))
        }
    }

    /// Also stops it when it rings.
    func cancel(_ id: UUID) {
        countdowns.removeAll { $0.id == id }
        changed()
    }

    /// Five more minutes from now.
    func snooze(_ id: UUID) {
        update(id) {
            $0.state = .running(end: now().addingTimeInterval(Self.snooze))
            $0.total = Self.snooze
        }
    }

    func cancelAll() {
        guard !countdowns.isEmpty else { return }
        countdowns = []
        changed()
    }

    private func update(_ id: UUID, _ change: (inout Countdown) -> Void) {
        guard let index = countdowns.firstIndex(where: { $0.id == id }) else { return }
        change(&countdowns[index])
        changed()
    }

    private func changed() {
        countdowns.sort { ($0.end ?? .distantFuture, $0.id.uuidString) < ($1.end ?? .distantFuture, $1.id.uuidString) }
        do {
            try file.save(countdowns)
        } catch {
            Log.app.error("Could not save the timers: \(error.localizedDescription, privacy: .public)")
        }
        check()
    }

    // MARK: Time

    /// Looks what is over and waits for what comes next.
    func check() {
        let date = now()
        let due = countdowns.filter { $0.isDue(at: date) }
        let known = ringing
        let next = due.compactMap { countdown -> Ringing? in
            guard let end = countdown.end else { return nil }
            return known.first { $0.countdown == countdown }
                ?? Ringing(countdown: countdown, end: end, isLate: date.timeIntervalSince(end) > Self.punctual)
        }
        if next != known {
            let isNew = next.contains { !known.contains($0) }
            ringing = next
            if next.isEmpty {
                sound.stop()
            } else if isNew, Defaults[.countdownSound] {
                // Whoever wakes the Mac hours later is told once, not alarmed.
                sound.play(repeating: next.contains { !$0.isLate })
            }
        }
        lastCheck = date

        // An hour before the end alarms get their place, and clocks get narrower.
        let moments = countdowns.compactMap(\.end).flatMap { [$0, $0.addingTimeInterval(-Countdown.announcedAhead)] }.filter { $0 > date }
        if let moment = moments.min() {
            timer.schedule(at: moment) { [weak self] in self?.check() }
        } else {
            timer.cancel()
        }
    }
}

// MARK: - Sound

@MainActor
protocol CountdownSound {
    /// - Parameter repeating: Until stopped, but not forever.
    func play(repeating: Bool)
    func stop()
}

@MainActor
final class SystemCountdownSound: CountdownSound {
    private static let interval: Duration = .milliseconds(1_600)
    private static let repetitions = 36
    private var task: Task<Void, Never>?
    private lazy var sound = NSSound(named: "Glass")

    func play(repeating: Bool) {
        stop()
        task = Task { [weak self] in
            for _ in 0..<(repeating ? Self.repetitions : 1) {
                guard let self, !Task.isCancelled else { return }
                self.sound?.stop()
                self.sound?.play()
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        sound?.stop()
    }
}
