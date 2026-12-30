//
//  ContourLine.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  The light along the visible edge of the closed notch. Core Animation moves
//  it, so SwiftUI draws nothing while an agent works or waits. A line that
//  tells how far something is moves once per second at most.
//

import Combine
import SwiftUI

struct ContourLine: NSViewRepresentable {
    let style: ContourStyle
    /// In the coordinates of the canvas, from its top.
    let notch: CGRect
    let shape: NotchShape
    let isThick: Bool

    func makeNSView(context: Context) -> ContourView { ContourView() }

    func updateNSView(_ view: ContourView, context: Context) {
        view.show(style, along: Self.path(shape, in: notch), length: notch.width + 2 * notch.height, isThick: isThick)
    }

    /// The edge without the side at the top of the display, from left to right,
    /// just inside the black so that it reads on any desktop.
    static func path(_ shape: NotchShape, in rect: CGRect) -> CGPath {
        let inset = rect.insetBy(dx: 1, dy: 0)
        let edge = CGMutablePath()
        // The last line of the shape is the one along the top.
        var points = 0
        shape.path(in: CGRect(x: inset.minX, y: 0, width: max(0, inset.width), height: max(0, rect.height - 1))).cgPath
            .applyWithBlock { element in
                let p = element.pointee.points
                switch element.pointee.type {
                case .moveToPoint: edge.move(to: p[0])
                case .addLineToPoint:
                    points += 1
                    if points < 4 { edge.addLine(to: p[0]) }
                case .addQuadCurveToPoint: edge.addQuadCurve(to: p[1], control: p[0])
                default: break
                }
            }
        return edge
    }
}

final class ContourView: NSView {
    static let width: CGFloat = 1.8
    static let thickWidth: CGFloat = 2.4
    private static let runningKey = "running", callingKey = "calling"
    /// Share of the edge that the running light covers, and how long a lap takes.
    private static let tail = 0.22
    private static let lap = 2.2
    private static let breath = 1.5
    /// Of the shadow, which fades to nothing.
    private static let glow: CGFloat = 2.5
    private static let glowOpacity: Float = 0.8

    private let line = CAShapeLayer()
    /// Under the running light, so that the edge is there while the light is elsewhere.
    private let rest = CAShapeLayer()
    private let strokes = CALayer()
    private let gradient = CAGradientLayer()

    private var style: ContourStyle?
    private var length: CGFloat = 0
    private var timer: Timer?
    private var budget: AnyCancellable?
    private var occlusion: NSObjectProtocol?
    private var isCovered = false
    /// Also before the window is there: what is added to it by then would not run. Replaced by
    /// tests, whose windows nobody sees.
    static var isCovered: (NSWindow) -> Bool = { !$0.occlusionState.contains(.visible) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for shape in [rest, line] {
            shape.fillColor = nil
            shape.lineCap = .round
            shape.lineJoin = .round
            strokes.addSublayer(shape)
        }
        // Kept as a picture with its shadow, so that breathing does not make either again.
        line.shadowOffset = .zero
        line.shadowRadius = Self.glow
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.addSublayer(strokes)
        budget = MotionBudget.shared.$level.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            MainActor.assumeIsolated { self?.move() }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let occlusion { NotificationCenter.default.removeObserver(occlusion) }
        occlusion = nil
        guard let window else {
            stop()
            return
        }
        let scale = window.backingScaleFactor
        [line, rest].forEach { $0.contentsScale = scale }
        line.rasterizationScale = scale
        occlusion = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.look() }
        }
        isCovered = Self.isCovered(window)
        move()
    }

    private func look() {
        guard let window else { return }
        let isNowCovered = Self.isCovered(window)
        guard isNowCovered != isCovered else { return }
        isCovered = isNowCovered
        move()
    }

    // MARK: - Drawing

    func show(_ style: ContourStyle, along path: CGPath, length: CGFloat, isThick: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let width = isThick ? Self.thickWidth : Self.width
        for shape in [rest, line] { shape.path = path }
        line.lineWidth = width
        rest.lineWidth = width
        self.length = length
        let box = path.boundingBoxOfPath.insetBy(dx: -3 * Self.glow - 2, dy: -3 * Self.glow - 2)
        if style.colors.count > 1, !box.isEmpty {
            gradient.frame = box
            strokes.frame = CGRect(origin: CGPoint(x: -box.minX, y: -box.minY), size: bounds.size)
        } else {
            strokes.frame = bounds
        }
        if style != self.style {
            let isNew = self.style?.light != style.light
            self.style = style
            paint(style)
            if isNew { move() }
        }
        CATransaction.commit()
    }

    private func paint(_ style: ContourStyle) {
        let isGradient = style.colors.count > 1
        let color = isGradient ? NSColor.white : style.colors.first ?? .white
        line.strokeColor = color.cgColor
        line.shadowColor = color.cgColor
        rest.strokeColor = color.withAlphaComponent(0.2).cgColor
        gradient.colors = style.colors.map(\.cgColor)
        if isGradient, gradient.mask == nil {
            strokes.removeFromSuperlayer()
            gradient.mask = strokes
            layer?.addSublayer(gradient)
        } else if !isGradient, gradient.mask != nil {
            gradient.mask = nil
            gradient.removeFromSuperlayer()
            layer?.addSublayer(strokes)
        }
    }

    // MARK: - Moving

    /// Whether anything keeps the display busy. For tests.
    var isAnimating: Bool { line.animation(forKey: Self.runningKey) != nil || strokes.animation(forKey: Self.callingKey) != nil }
    var isFollowing: Bool { timer != nil }
    var shownShare: CGFloat { line.strokeEnd - line.strokeStart }

    private func stop() {
        timer?.invalidate()
        timer = nil
        line.removeAnimation(forKey: Self.runningKey)
        strokes.removeAnimation(forKey: Self.callingKey)
    }

    private func move() {
        stop()
        guard let style, window != nil else { return }
        let level = isCovered ? .paused : MotionBudget.shared.level
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        rest.isHidden = style.light != .running
        // The shadow of a line that runs would be made again for every frame, so it has none.
        let isRunning = style.light == .running && level == .full
        line.shouldRasterize = !isRunning
        line.shadowOpacity = isRunning ? 0 : Self.glowOpacity
        strokes.opacity = 1
        switch style.light {
        case .progress(let progress):
            set(progress.value(at: .now))
            guard level != .paused, let interval = progress.interval(length: length) else { return }
            let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    self?.set(progress.value(at: .now))
                    CATransaction.commit()
                }
            }
            timer.tolerance = interval / 5
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        case .running:
            // Standing still it is a line all around, not a piece of one.
            set(1)
            guard level == .full else {
                strokes.opacity = 0.6
                return
            }
            let end = CAKeyframeAnimation(keyPath: "strokeEnd"), start = CAKeyframeAnimation(keyPath: "strokeStart")
            let way = 1 + Self.tail
            for animation in [end, start] {
                animation.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
            }
            end.values = [0, 1, 1]
            end.keyTimes = [0, NSNumber(value: 1 / way), 1]
            start.values = [0, 0, 1]
            start.keyTimes = [0, NSNumber(value: Self.tail / way), 1]
            let group = CAAnimationGroup()
            group.animations = [end, start]
            group.duration = Self.lap
            group.repeatCount = .infinity
            group.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
            line.add(group, forKey: Self.runningKey)
        case .calling:
            set(1)
            guard level == .full else { return }
            let breath = CABasicAnimation(keyPath: "opacity")
            breath.fromValue = 1
            breath.toValue = 0.35
            breath.duration = Self.breath / 2
            breath.autoreverses = true
            breath.repeatCount = .infinity
            breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            breath.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 20)
            strokes.add(breath, forKey: Self.callingKey)
        }
    }

    #if DEBUG
    /// The running light as in a photograph. For tests.
    func pose(from start: CGFloat, to end: CGFloat) {
        stop()
        strokes.opacity = 1
        line.shadowOpacity = 0
        (line.strokeStart, line.strokeEnd) = (start, end)
    }
    #endif

    private func set(_ share: Double) {
        line.strokeStart = 0
        line.strokeEnd = share
        // A round cap would leave a dot where nothing is.
        line.isHidden = share <= 0.001
    }
}
