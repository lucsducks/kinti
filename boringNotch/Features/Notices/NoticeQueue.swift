//
//  NoticeQueue.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Whose turn it is under the closed notch. Notices come one after the other,
//  never on top of each other, and those of the same kind share one turn. What
//  they say stays with whoever sends them.
//

import Combine
import Foundation

enum ClosedNotice: Int, CaseIterable {
    // The most urgent first, which is the order they wait in.
    case agents, app, headphones, power, song

    /// Only worth telling right away.
    var isFleeting: Bool { self == .song || self == .power }
}

@MainActor
final class NoticeQueue: ObservableObject {
    static let shared = NoticeQueue(isBlocked: {
        BoringViewCoordinator.shared.isInterruptShowing || MeetingNotifier.shared.current != nil
            || !CountdownCenter.shared.ringing.isEmpty || QuickNoteController.shared.session != nil
    })

    private struct Entry {
        let notice: ClosedNotice
        var duration: Duration
        let since: ContinuousClock.Instant
        var whenOver: () -> Void
    }

    /// Something fleeting that had to wait longer than this is no longer news.
    static let patience: Duration = .seconds(6)

    @Published private(set) var current: ClosedNotice?
    private var running: Entry?
    private var end = ContinuousClock.now
    private(set) var waiting: [ClosedNotice] = []
    private var entries: [ClosedNotice: Entry] = [:]
    private var task: Task<Void, Never>?

    /// While something else has the place, like the volume or a card.
    private let isBlocked: () -> Bool
    /// Between two of them, so that the second is seen to be another one.
    private let gap: Duration
    private let look: Duration

    init(gap: Duration = .milliseconds(350), look: Duration = .milliseconds(200), isBlocked: @escaping () -> Bool = { false }) {
        self.gap = gap
        self.look = look
        self.isBlocked = isBlocked
    }

    /// - Parameter whenOver: Not called when it is taken away by `remove`.
    func add(_ notice: ClosedNotice, for duration: Duration, whenOver: @escaping () -> Void = {}) {
        let entry = Entry(notice: notice, duration: duration, since: .now, whenOver: whenOver)
        if running?.notice == notice {
            running = entry
            end = .now + duration
            return
        }
        if entries.updateValue(entry, forKey: notice) == nil {
            waiting.append(notice)
            waiting.sort { $0.rawValue < $1.rawValue }
        }
        guard task == nil else { return }
        if !isBlocked() { showNext() }
        task = Task { [weak self] in await self?.run() }
    }

    func remove(_ notice: ClosedNotice) {
        waiting.removeAll { $0 == notice }
        entries[notice] = nil
        guard running?.notice == notice else { return }
        running = nil
        current = nil
    }

    private func showNext() {
        while !waiting.isEmpty {
            let notice = waiting.removeFirst()
            guard let entry = entries.removeValue(forKey: notice) else { continue }
            if notice.isFleeting, ContinuousClock.now - entry.since > Self.patience {
                entry.whenOver()
                continue
            }
            running = entry
            end = .now + entry.duration
            current = notice
            return
        }
    }

    private func run() async {
        while true {
            // It may be extended or taken away meanwhile.
            while running != nil, ContinuousClock.now < end {
                try? await Task.sleep(for: min(end - .now, look))
            }
            if let over = running {
                running = nil
                current = nil
                over.whenOver()
            }
            guard !waiting.isEmpty else { break }
            try? await Task.sleep(for: gap)
            while isBlocked() { try? await Task.sleep(for: look) }
            showNext()
        }
        task = nil
    }
}
