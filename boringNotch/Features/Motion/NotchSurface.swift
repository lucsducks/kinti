//
//  NotchSurface.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  The black shape: the notch and, beside it, the bubble. It is drawn inside
//  a canvas that never changes size, so neither the window nor the content is
//  laid out again while it moves. What is drawn, what the content is clipped
//  to and what reacts to the pointer all come from the same numbers.
//

import SwiftUI

/// Everything about the shape that moves.
struct NotchMetrics: Equatable {
    var width: CGFloat = 0
    var height: CGFloat = 0
    var topRadius: CGFloat = 0
    var bottomRadius: CGFloat = 0
    /// 0 inside the notch, 1 beside it.
    var bubble: CGFloat = 0

    var area: CGFloat { width * height }
}

/// Size and place of the bubble.
struct NotchBubbleMetrics: Equatable {
    static let gap: CGFloat = 8
    /// Below this it is still hidden behind the notch.
    static let visibleFrom: CGFloat = 0.03

    var width: CGFloat = 64
    var height: CGFloat = 26
    /// Of the notch it belongs to, for the bubble is centered on it.
    var notchHeight: CGFloat = 32

    init(width: CGFloat = 64, notchHeight: CGFloat = 32) {
        self.width = width
        self.notchHeight = notchHeight
        height = min(26, max(13, notchHeight - 6))
    }
}

/// Where things are for given metrics, in the coordinates of the canvas:
/// centered horizontally, hanging from the top.
struct NotchOutline {
    let metrics: NotchMetrics
    let bubble: NotchBubbleMetrics
    let canvasWidth: CGFloat
    var extents = NotchExtents()
    var revealed: NotchSide?

    var notchRect: CGRect {
        CGRect(x: (canvasWidth - metrics.width) / 2, y: 0, width: max(0, metrics.width), height: max(0, metrics.height))
    }

    /// The notch without the side that was drawn back for the menu bar.
    var uncoveredNotchRect: CGRect {
        let rect = notchRect
        let minX = revealed == .left ? max(rect.minX, rect.midX - extents.left) : rect.minX
        let maxX = revealed == .right ? min(rect.maxX, rect.midX + extents.right) : rect.maxX
        return CGRect(x: minX, y: rect.minY, width: max(0, maxX - minX), height: rect.height)
    }

    var isBubbleVisible: Bool { metrics.bubble > NotchBubbleMetrics.visibleFrom }

    var bubbleScale: CGFloat { 0.7 + 0.3 * min(max(metrics.bubble, 0), 1) }

    /// Before scaling. Comes out from behind the notch's right edge.
    var bubbleFrame: CGRect {
        CGRect(
            x: notchRect.maxX - bubble.width + metrics.bubble * (bubble.width + NotchBubbleMetrics.gap),
            y: (bubble.notchHeight - bubble.height) / 2,
            width: bubble.width, height: bubble.height
        )
    }

    /// As drawn.
    var bubbleRect: CGRect? {
        guard isBubbleVisible else { return nil }
        let frame = bubbleFrame
        return frame.insetBy(dx: frame.width * (1 - bubbleScale) / 2, dy: frame.height * (1 - bubbleScale) / 2)
    }

    /// What reacts to the pointer.
    var sensitivePath: Path {
        var path = Path(uncoveredNotchRect)
        if let bubbleRect {
            path.addPath(Path(roundedRect: bubbleRect, cornerRadius: bubbleRect.height / 2))
        }
        return path
    }

    /// How far the bubble reaches when it is out, from the middle of the display.
    static func bubbleSpan(notchWidth: CGFloat, bubble: NotchBubbleMetrics) -> ClosedRange<CGFloat> {
        let start = notchWidth / 2 + NotchBubbleMetrics.gap
        return start...(start + bubble.width)
    }
}

/// The notch's own shape, at the top middle of a larger canvas.
private struct NotchBodyShape: Shape {
    var base: NotchRevealShape<NotchShape>
    let size: CGSize

    var animatableData: NotchRevealShape<NotchShape>.AnimatableData {
        get { base.animatableData }
        set { base.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        base.path(in: CGRect(x: rect.midX - size.width / 2, y: rect.minY, width: size.width, height: size.height))
    }
}

private struct FixedPathShape: Shape {
    let fixed: Path
    func path(in _: CGRect) -> Path { fixed }
}

/// Where the pointer is, and whether that is on the notch. Not observed, for
/// moving the pointer must not draw anything.
@MainActor
private final class PointerOnNotch {
    var point: CGPoint?
    private var isInside = false

    func report(in area: CGRect, to action: (Bool) -> Void) {
        // The top edge of the display counts, the pointer cannot go further.
        let isNowInside = point.map { area.insetBy(dx: 0, dy: -1).contains($0) } ?? false
        guard isNowInside != isInside else { return }
        isInside = isNowInside
        action(isNowInside)
    }
}

/// Puts the content on the shape. Being animatable, its body runs with the
/// numbers in between for every frame, so the area that reacts to the pointer
/// is always the visible one.
struct NotchSurface<Bubble: View>: ViewModifier, Animatable {
    var metrics: NotchMetrics
    let bubbleMetrics: NotchBubbleMetrics
    let canvas: CGSize
    let extents: NotchExtents
    let revealed: NotchSide?
    let hasShadow: Bool
    let isInvisible: Bool
    /// The pointer comes onto the notch or leaves it. The bubble does not count.
    let onHover: (Bool) -> Void
    @ViewBuilder let bubble: Bubble
    /// Looked up once here instead of for every frame.
    var change = NotchMotion.quick
    @State private var pointer = PointerOnNotch()

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat>> {
        get {
            .init(.init(metrics.width, metrics.height), .init(.init(metrics.topRadius, metrics.bottomRadius), metrics.bubble))
        }
        set {
            metrics.width = newValue.first.first
            metrics.height = newValue.first.second
            metrics.topRadius = newValue.second.first.first
            metrics.bottomRadius = newValue.second.first.second
            metrics.bubble = newValue.second.second
        }
    }

    func body(content: Content) -> some View {
        let outline = NotchOutline(
            metrics: metrics, bubble: bubbleMetrics, canvasWidth: canvas.width, extents: extents, revealed: revealed
        )
        let shape = NotchBodyShape(
            base: NotchRevealShape(
                NotchShape(topCornerRadius: max(0, metrics.topRadius), bottomCornerRadius: max(0, metrics.bottomRadius)),
                extents: extents, revealed: revealed
            ),
            size: outline.notchRect.size
        )
        let area = outline.uncoveredNotchRect
        ZStack(alignment: .topLeading) {
            if outline.isBubbleVisible {
                bubble
                    .frame(width: bubbleMetrics.width, height: bubbleMetrics.height)
                    .background(.black, in: Capsule())
                    .contentShape(Capsule())
                    .scaleEffect(outline.bubbleScale)
                    .offset(x: outline.bubbleFrame.minX, y: outline.bubbleFrame.minY)
            }
            content
                .frame(width: canvas.width, height: canvas.height, alignment: .top)
                // As a group: otherwise every view inside gets a mask of its own,
                // and all of them are made again for every frame.
                .compositingGroup()
                .clipShape(shape)
                .background {
                    shape
                        .fill(.black)
                        .shadow(color: hasShadow ? .black.opacity(0.7) : .clear, radius: 6)
                        .animation(change, value: hasShadow)
                }
                .animation(change, value: revealed)
                .opacity(isInvisible ? 0.01 : 1)
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        // Hovering goes by the frame of a view, whatever its content shape is:
        // `onHover` would react to the whole window. So it is looked up here,
        // when the pointer moves and when the shape does.
        .onContinuousHover(coordinateSpace: .local) { phase in
            if case .active(let point) = phase { pointer.point = point } else { pointer.point = nil }
            pointer.report(in: area, to: onHover)
        }
        .onChange(of: area) { _, area in pointer.report(in: area, to: onHover) }
        .contentShape(FixedPathShape(fixed: outline.sensitivePath))
    }
}
