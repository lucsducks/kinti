//
//  PointerIntent.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import AppKit

/// Tells a pointer that has come to the notch from one that crosses it.
@MainActor
enum PointerIntent {
    static let interval: Duration = .milliseconds(40)
    /// In points per interval; more than this is still on its way.
    static let stillness: CGFloat = 10

    /// Replaced by tests.
    static var location: () -> CGPoint = { NSEvent.mouseLocation }

    /// Waits until the pointer has almost stopped, in a place that counts. A flick to the top edge
    /// stops there, so this takes no longer than one interval when it is meant.
    /// - Returns: false when the task was cancelled, for the pointer has left.
    static func rests(where isWanted: (CGPoint) -> Bool = { _ in true }) async -> Bool {
        var last = location()
        while true {
            do { try await Task.sleep(for: interval) } catch { return false }
            let current = location()
            if hypot(current.x - last.x, current.y - last.y) < stillness, isWanted(current) { return true }
            last = current
        }
    }
}
