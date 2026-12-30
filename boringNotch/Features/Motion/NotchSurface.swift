//
//  NotchSurface.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  The black shape, the light along its edge and, below the open notch, the
//  bar. It is drawn inside a canvas that never changes size, so neither the
//  window nor the content is laid out again while it moves. What is drawn,
//  what the content is clipped to and what reacts to the pointer all come
//  from the same numbers.
//

import SwiftUI

/// Everything about the shape that moves.
struct NotchMetrics: Equatable {
    var width: CGFloat = 0
    var height: CGFloat = 0
    var topRadius: CGFloat = 0
    var bottomRadius: CGFloat = 0
    /// 0 without the bar below, 1 with it.
    var bar: CGFloat = 0

    var area: CGFloat { width * height }
}

/// Where things are for given metrics, in the coordinates of the canvas:
/// centered horizontally, hanging from the top.
struct NotchOutline {
    /// What counts as being on the notch.
    struct HoverArea: Equatable {
        let notch: CGRect
        /// From the panel down to the end of the bar, so that the pointer gets there.
        let bridge: CGRect?

        func contains(_ point: CGPoint) -> Bool {
            // The top edge of the display counts, the pointer cannot go further.
            notch.insetBy(dx: 0, dy: -1).contains(point) || bridge?.contains(point) == true
        }
    }

    /// Below this the bar is neither drawn nor there for the pointer.
    static let barVisibleFrom: CGFloat = 0.05

    let metrics: NotchMetrics
    /// Zero while there is none, which is always the case when closed.
    var barSize: CGSize = .zero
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

    var barRect: CGRect? {
        guard barSize.width > 0, metrics.bar > Self.barVisibleFrom else { return nil }
        return CGRect(
            x: (canvasWidth - barSize.width) / 2, y: metrics.height + SectionBarMetrics.gap, width: barSize.width, height: barSize.height
        )
    }

    var hoverArea: HoverArea {
        HoverArea(notch: uncoveredNotchRect, bridge: barRect.map { bar in
            CGRect(x: bar.minX, y: metrics.height - 1, width: bar.width, height: bar.maxY - metrics.height + 1)
        })
    }

    /// What takes clicks: only what is drawn.
    var sensitivePath: Path {
        var path = Path(uncoveredNotchRect)
        if let barRect {
            path.addPath(Path(roundedRect: barRect, cornerRadius: barRect.height / 2))
        }
        return path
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

    func report(in area: NotchOutline.HoverArea, to action: (Bool) -> Void) {
        let isNowInside = point.map(area.contains) ?? false
        guard isNowInside != isInside else { return }
        isInside = isNowInside
        action(isNowInside)
    }
}

/// Puts the content on the shape. Being animatable, its body runs with the
/// numbers in between for every frame, so the area that reacts to the pointer
/// is always the visible one.
struct NotchSurface<Bar: View>: ViewModifier, Animatable {
    var metrics: NotchMetrics
    /// Zero as soon as the notch is to close, so that the bar does not hold the pointer.
    let barSize: CGSize
    let canvas: CGSize
    let extents: NotchExtents
    let revealed: NotchSide?
    let hasShadow: Bool
    let isInvisible: Bool
    /// The light along the edge, nil without anything to tell.
    let contour: ContourStyle?
    let isContourThick: Bool
    /// The pointer comes onto the notch or leaves it.
    let onHover: (Bool) -> Void
    @ViewBuilder let bar: Bar
    /// Looked up once here instead of for every frame.
    var change = NotchMotion.quick
    @State private var pointer = PointerOnNotch()

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat>> {
        get {
            .init(.init(metrics.width, metrics.height), .init(.init(metrics.topRadius, metrics.bottomRadius), metrics.bar))
        }
        set {
            metrics.width = newValue.first.first
            metrics.height = newValue.first.second
            metrics.topRadius = newValue.second.first.first
            metrics.bottomRadius = newValue.second.first.second
            metrics.bar = newValue.second.second
        }
    }

    func body(content: Content) -> some View {
        let outline = NotchOutline(metrics: metrics, barSize: barSize, canvasWidth: canvas.width, extents: extents, revealed: revealed)
        let notchShape = NotchShape(topCornerRadius: max(0, metrics.topRadius), bottomCornerRadius: max(0, metrics.bottomRadius))
        let shape = NotchBodyShape(
            base: NotchRevealShape(notchShape, extents: extents, revealed: revealed), size: outline.notchRect.size
        )
        let area = outline.hoverArea
        ZStack(alignment: .topLeading) {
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
            // A side that was drawn back has no edge to follow.
            if let contour, revealed == nil, !isInvisible {
                ContourLine(style: contour, notch: outline.notchRect, shape: notchShape, isThick: isContourThick)
                    .frame(width: canvas.width, height: canvas.height)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.opacity.animation(change))
            }
            if let rect = outline.barRect {
                bar
                    .frame(width: rect.width, height: rect.height)
                    .opacity(min(max(metrics.bar, 0), 1))
                    .offset(x: rect.minX, y: rect.minY)
            }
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
