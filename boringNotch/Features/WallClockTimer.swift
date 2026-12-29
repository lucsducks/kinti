//
//  WallClockTimer.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import Foundation

/// Fires once at a time of day. The clock goes on while the Mac sleeps, so a
/// time that passed meanwhile fires on waking up.
@MainActor
final class WallClockTimer {
    private var source: DispatchSourceTimer?

    var isScheduled: Bool { source != nil }

    func schedule(at date: Date, action: @escaping @MainActor () -> Void) {
        cancel()
        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(wallDeadline: .now() + max(0, date.timeIntervalSinceNow), leeway: .milliseconds(50))
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.cancel()
                action()
            }
        }
        self.source = source
        source.resume()
    }

    func cancel() {
        source?.cancel()
        source = nil
    }

    deinit { source?.cancel() }
}
