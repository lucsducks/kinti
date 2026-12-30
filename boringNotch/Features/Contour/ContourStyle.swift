//
//  ContourStyle.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  What the light along the edge of the closed notch says.
//

import AppKit

/// A share that changes evenly over time, so that it can be read at any
/// moment without being told again.
struct ContourProgress: Equatable {
    let base: Double
    var since = Date.distantPast
    var perSecond: Double = 0

    func value(at date: Date) -> Double {
        guard perSecond != 0 else { return min(max(base, 0), 1) }
        return min(max(base + date.timeIntervalSince(since) * perSecond, 0), 1)
    }

    /// How often it is worth drawing: when the line has moved by half a point,
    /// and never more than once per second.
    func interval(length: CGFloat) -> TimeInterval? {
        guard perSecond != 0, length > 0 else { return nil }
        return min(max(0.5 / (abs(perSecond) * length), 1), 30)
    }

    static func song(elapsed: TimeInterval, duration: TimeInterval, at date: Date, rate: Double) -> ContourProgress {
        guard duration > 0 else { return ContourProgress(base: 0) }
        return ContourProgress(base: elapsed / duration, since: date, perSecond: rate / duration)
    }

    /// Empties until the end.
    static func countdown(_ countdown: Countdown) -> ContourProgress {
        let total = max(countdown.length, 1)
        guard let end = countdown.end else { return ContourProgress(base: countdown.remaining(at: .now) / total) }
        return ContourProgress(base: 0, since: end, perSecond: -1 / total)
    }

    /// Closes until the meeting starts.
    static func approach(to start: Date, over time: TimeInterval) -> ContourProgress {
        ContourProgress(base: 1, since: start, perSecond: 1 / time)
    }
}

struct ContourStyle: Equatable {
    enum Light: Equatable {
        /// A line as long as the share.
        case progress(ContourProgress)
        /// Runs along the edge.
        case running
        /// The whole edge, breathing.
        case calling
    }

    let light: Light
    /// One, or two from left to right.
    let colors: [NSColor]

    static let orange = NSColor(srgbRed: 1, green: 0.624, blue: 0.039, alpha: 1)
    static let blue = NSColor(srgbRed: 0.494, green: 0.878, blue: 1, alpha: 1)

    static let working = ContourStyle(light: .running, colors: [.white])
    static let waiting = ContourStyle(light: .calling, colors: [orange])
}
