//
//  NotchMotion.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Every spring and duration of the notch. The shape moves with a spring that
//  keeps its speed when it is sent somewhere else halfway; what is inside
//  leaves at once and comes in once the shape has made room for it.
//

import AppKit
import Defaults
import SwiftUI

enum NotchMotion {
    struct Spring: Equatable {
        let response: Double
        /// 1 does not bounce.
        let damping: Double
    }

    static let opening = Spring(response: 0.38, damping: 0.8)
    static let closing = Spring(response: 0.32, damping: 1)

    /// Content fades out this fast, before the shape could cut into it.
    static let exitDuration = 0.07
    static let entranceDuration = 0.22
    /// Between the shape starting to move and the first content coming in.
    static let growingEntranceDelay = 0.085
    static let foldingEntranceDelay = 0.07
    static let entranceStagger = 0.028
    /// Later ones come in together with the last, or a long list would lag.
    static let maximumEntranceStep = 5
    /// All that moves when the user asked for less motion.
    static let reducedFade = 0.15

    /// How far content comes from.
    static let entranceOffset: CGFloat = -5
    static let entranceScale: CGFloat = 0.98
    static let entranceBlur: CGFloat = 5

    static var speed: Double { max(Defaults[.animationSpeedMultiplier], 0.1) }

    static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // MARK: The shape

    static func spring(growing: Bool) -> Spring { growing ? opening : closing }

    /// nil means at once.
    static func shape(growing: Bool, reduceMotion: Bool) -> Animation? {
        guard !reduceMotion, Defaults[.enableOpeningAnimation] else { return nil }
        let spring = spring(growing: growing)
        return .spring(response: spring.response / speed, dampingFraction: spring.damping)
    }

    // MARK: Content

    static func entranceDelay(step: Int, growing: Bool) -> Double {
        (growing ? growingEntranceDelay : foldingEntranceDelay)
            + Double(min(max(step, 0), maximumEntranceStep)) * entranceStagger
    }

    static func entrance(step: Int, growing: Bool, reduceMotion: Bool) -> Animation? {
        guard Defaults[.enableOpeningAnimation] else { return nil }
        if reduceMotion { return .easeOut(duration: reducedFade) }
        return .timingCurve(0.2, 0.9, 0.3, 1, duration: entranceDuration / speed)
            .delay(entranceDelay(step: step, growing: growing) / speed)
    }

    static var exit: Animation { .linear(duration: exitDuration / speed) }

    // MARK: Things that move inside

    /// A value or a selection changes.
    static var change: Animation { calm(.smooth(duration: 0.3 / speed)) }
    /// Hover, buttons, something small.
    static var quick: Animation { calm(.smooth(duration: 0.2 / speed)) }
    /// Follows the pointer or the fingers.
    static var touch: Animation { calm(.interactiveSpring(response: 0.18 / speed, dampingFraction: 0.62)) }
    static var interactive: Animation { calm(.interactiveSpring(response: opening.response / speed, dampingFraction: opening.damping)) }

    private static func calm(_ animation: Animation) -> Animation {
        reducesMotion ? .easeInOut(duration: reducedFade) : animation
    }
}

// MARK: - Content coming and going

/// Whether the shape around the content is growing, which decides how long
/// the content waits.
private struct NotchIsGrowingKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var notchIsGrowing: Bool {
        get { self[NotchIsGrowingKey.self] }
        set { self[NotchIsGrowingKey.self] = newValue }
    }
}

private struct NotchEntrance: ViewModifier {
    let step: Int
    @State private var isShown = false
    @Environment(\.notchIsGrowing) private var isGrowing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isStill = isShown || reduceMotion
        content
            .opacity(isShown ? 1 : 0)
            .blur(radius: isStill ? 0 : NotchMotion.entranceBlur)
            .scaleEffect(isStill ? 1 : NotchMotion.entranceScale, anchor: .top)
            .offset(y: isStill ? 0 : NotchMotion.entranceOffset)
            .onAppear {
                withAnimation(NotchMotion.entrance(step: step, growing: isGrowing, reduceMotion: reduceMotion)) {
                    isShown = true
                }
            }
    }
}

extension View {
    /// Comes in after the shape, one step after the other.
    func notchEntrance(step: Int = 0) -> some View {
        modifier(NotchEntrance(step: step))
    }

    /// Leaves at once. How it comes in is up to `notchEntrance`.
    func notchExit() -> some View {
        transition(.asymmetric(insertion: .identity, removal: .opacity.animation(NotchMotion.exit)))
    }
}
