//
//  AgentActivityLiveActivity.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Closed-notch pill for the agent activity feed: who on the left, how
//  many or for how long on the right.
//

import SwiftUI

/// Sizes of the closed pill. ContentView sizes the chin from here too.
struct AgentPillMetrics: Equatable {
    /// How far the pill reaches out beside the hardware's notch.
    static let sideWidth: CGFloat = 44.5
    /// `closedNotchSize` is this much wider than the hardware's notch.
    static let notchSlack: CGFloat = 4
    /// Padding ContentView adds on either side of closed content.
    static let edgePadding = cornerRadiusInsets.closed.bottom
    /// The shape's edge curves in by this much, so what is visible beside the
    /// notch is off the middle of the side.
    static let edgeCurve = cornerRadiusInsets.closed.top

    let closedNotchWidth: CGFloat
    /// Set while a notice needs the notch to be wider than the pill.
    var minimumWidth: CGFloat = 0
    /// More than usual for something longer than a symbol.
    var sideWidth: CGFloat = AgentPillMetrics.sideWidth

    /// As drawn, including ContentView's padding.
    var totalWidth: CGFloat {
        max(minimumWidth, closedNotchWidth - Self.notchSlack + 2 * sideWidth)
    }

    /// Layout width of either side, without the padding.
    var slotWidth: CGFloat { sideWidth - Self.edgePadding }
    var gapWidth: CGFloat { max(0, totalWidth - 2 * Self.edgePadding - 2 * slotWidth) }

    /// Room for content between the shape's edge and the notch.
    var visibleWidth: CGFloat { sideWidth - Self.edgeCurve }
    /// From the middle of the slot to the middle of what is visible.
    var outwardOffset: CGFloat { (Self.edgePadding - Self.edgeCurve) / 2 }

    /// Follows the height of the notch or menu bar, which is anything from 15
    /// to 43 points depending on the display, but stays readable in low ones.
    static func iconSize(notchHeight: CGFloat) -> CGFloat {
        min(max(notchHeight * 0.42, 9), 15)
    }

    static func textSize(notchHeight: CGFloat) -> CGFloat { min(iconSize(notchHeight: notchHeight), 11) }
}

private struct ClosedNotchMinimumWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// How wide the closed notch is drawn at least, e.g. for a notice below it.
    var closedNotchMinimumWidth: CGFloat {
        get { self[ClosedNotchMinimumWidthKey.self] }
        set { self[ClosedNotchMinimumWidthKey.self] = newValue }
    }
}

/// What a pill says.
struct AgentPillContent: Equatable {
    enum Badge: Equatable {
        /// How many are waiting.
        case count(Int)
        /// At work since then.
        case since(Date)
    }

    let symbol: String
    let badge: Badge
    let description: String

    /// Agents waiting for the user.
    init(waiting activities: [AgentActivity]) {
        symbol = AgentStyle.symbol(forAll: activities.map(\.source))
        badge = .count(activities.count)
        description = activities.map(AgentStyle.sentence).joined(separator: ". ")
    }

    init(_ request: ApprovalRequest, pending: Int) {
        symbol = "hand.raised.fill"
        badge = .count(pending)
        description = String(localized: "Approval requested in \(request.project): \(request.summary)")
    }

    /// Agents at work. The time is of the one that started first.
    init(working activities: [AgentActivity]) {
        symbol = AgentStyle.symbol(forAll: activities.map(\.source))
        badge = .since(activities.map(\.updatedAt).min() ?? .now)
        description = activities.map(AgentStyle.sentence).joined(separator: ". ")
    }
}

/// One thing on either side of the hardware's notch, each in the middle of
/// what is visible there.
struct NotchPill<Left: View, Right: View>: View {
    let metrics: AgentPillMetrics
    let height: CGFloat
    @ViewBuilder let left: Left
    @ViewBuilder let right: Right

    var body: some View {
        HStack(spacing: 0) {
            left
                .frame(width: metrics.visibleWidth)
                .offset(x: -metrics.outwardOffset)
                .frame(width: metrics.slotWidth)

            Color.clear.frame(width: metrics.gapWidth)

            right
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                // The light runs along the outer edge.
                .padding(.leading, 1)
                .padding(.trailing, 5)
                .frame(width: metrics.visibleWidth)
                .offset(x: metrics.outwardOffset)
                .frame(width: metrics.slotWidth)
        }
        .frame(height: height)
    }
}

struct AgentLiveActivity: View {
    @EnvironmentObject private var vm: BoringViewModel
    @Environment(\.closedNotchMinimumWidth) private var minimumWidth
    let content: AgentPillContent

    var body: some View {
        let height = vm.effectiveClosedNotchHeight
        NotchPill(metrics: AgentPillMetrics(closedNotchWidth: vm.closedNotchSize.width, minimumWidth: minimumWidth), height: height) {
            Image(systemName: content.symbol)
                .font(.system(size: AgentPillMetrics.iconSize(notchHeight: height), weight: .semibold))
        } right: {
            switch content.badge {
            case .count(let count):
                Text(verbatim: "\(count)")
                    .font(.system(size: AgentPillMetrics.textSize(notchHeight: height) + 2, weight: .bold).monospacedDigit())
            case .since(let date):
                TimelineView(.periodic(from: date, by: 60)) { context in
                    Text(verbatim: AgentStyle.age(since: date, now: max(context.date, .now)))
                        .font(.system(size: AgentPillMetrics.textSize(notchHeight: height), weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
        }
        .foregroundStyle(isCalling ? AgentTint.waiting.bright : .white)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.description)
        .help(content.description)
    }

    private var isCalling: Bool {
        if case .count = content.badge { return true }
        return false
    }
}

/// A meeting that is about to start.
struct MeetingLiveActivity: View {
    @EnvironmentObject private var vm: BoringViewModel
    @Environment(\.closedNotchMinimumWidth) private var minimumWidth
    @ObservedObject private var coordinator = BoringViewCoordinator.shared
    let meeting: MeetingNotice

    var body: some View {
        let height = vm.effectiveClosedNotchHeight
        TimelineView(.periodic(from: meeting.start.addingTimeInterval(-3_600), by: 60)) { context in
            let now = max(context.date, .now)
            NotchPill(metrics: AgentPillMetrics(closedNotchWidth: vm.closedNotchSize.width, minimumWidth: minimumWidth), height: height) {
                Image(systemName: "calendar")
                    .font(.system(size: AgentPillMetrics.iconSize(notchHeight: height), weight: .semibold))
            } right: {
                Text(verbatim: Self.wait(until: meeting.start, now: now))
                    .font(.system(size: AgentPillMetrics.textSize(notchHeight: height), weight: .semibold).monospacedDigit())
            }
            .foregroundStyle(.white)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "\(title), \(meeting.timing(now: now))"))
            .help(Text(verbatim: title))
        }
    }

    private var title: String {
        coordinator.isScreenLocked || meeting.title.isEmpty ? String(localized: "Meeting") : meeting.title
    }

    static func wait(until start: Date, now: Date) -> String {
        let left = start.timeIntervalSince(now)
        guard left > 0 else { return String(localized: "now", comment: "Something happened less than a minute ago") }
        return String(localized: "\(Int((left / 60).rounded(.up))) min", comment: "A number of minutes")
    }
}

// MARK: - Style

/// Whites, orange for what needs the person and red for what went wrong.
enum AgentTint: Equatable {
    case waiting, working, finished, failed

    init(_ state: AgentActivityState) {
        switch state {
        case .waiting: self = .waiting
        case .running: self = .working
        case .done: self = .finished
        case .error: self = .failed
        }
    }

    init(usedPercent: Double) {
        self = usedPercent < 90 ? .finished : .waiting
    }

    init(_ kind: AgentEvent.Kind) {
        switch kind {
        case .permission, .waiting, .limit: self = .waiting
        case .failed: self = .failed
        case .finished: self = .finished
        }
    }

    var color: Color {
        switch self {
        case .waiting: Color(red: 1, green: 0.62, blue: 0.04)
        case .working: .white
        case .finished: .white.opacity(0.6)
        case .failed: Color(red: 1, green: 0.41, blue: 0.38)
        }
    }

    /// For text and symbols beside the hardware's notch.
    var bright: Color { self == .waiting ? Color(red: 1, green: 0.70, blue: 0.25) : color }
}

/// Symbols and wording shared by everything that shows the feed.
enum AgentStyle {
    static let secondaryText = Color.white.opacity(0.65)
    static let separator = Color.white.opacity(0.1)

    static func symbol(for source: String) -> String {
        switch source.lowercased() {
        case "claude-code", "claude": return "sparkles"
        case "codex": return "curlybraces"
        case "github", "gitlab": return "arrow.triangle.pull"
        default: return "cpu"
        }
    }

    /// The common symbol, or a neutral one for a mix of agents.
    static func symbol(forAll sources: [String]) -> String {
        let symbols = Set(sources.map(symbol(for:)))
        return symbols.count == 1 ? symbols.first ?? "cpu" : "square.stack.fill"
    }

    static func symbol(for state: AgentActivityState) -> String {
        switch state {
        case .waiting: return "hourglass"
        case .done: return "checkmark.circle.fill"
        case .error: return "exclamationmark.triangle.fill"
        case .running: return "ellipsis.circle"
        }
    }

    static func sentence(for activity: AgentActivity) -> String {
        let name = activity.sourceDisplayName
        switch activity.state {
        case .waiting: return String(localized: "\(name) is waiting for you in \(activity.project)")
        case .done: return String(localized: "\(name) finished in \(activity.project)")
        case .error: return String(localized: "\(name) stopped with an error in \(activity.project)")
        case .running: return String(localized: "\(name) is working in \(activity.project)")
        }
    }

    static func sentence(for quota: QuotaReading) -> String {
        let name = AgentActivity.displayName(for: quota.source)
        let label = localizedLabel(quota.label)
        let used = Int(quota.usedPercent.rounded())
        guard let resetsAt = quota.resetsAt else {
            return String(localized: "\(name) · \(label): \(used)% used")
        }
        let reset = resetsAt.formatted(.relative(presentation: .named))
        return String(localized: "\(name) · \(label): \(used)% used, resets \(reset)")
    }

    /// "waiting for you", without saying who.
    static func shortState(_ state: AgentActivityState) -> String {
        switch state {
        case .waiting: return String(localized: "waits for you", comment: "State of a coding agent in a list")
        case .running: return String(localized: "working", comment: "State of a coding agent in a list")
        case .done: return String(localized: "finished", comment: "State of a coding agent in a list")
        case .error: return String(localized: "failed", comment: "State of a coding agent in a list")
        }
    }

    static func stateWithName(_ activity: AgentActivity) -> String {
        let name = activity.sourceDisplayName
        switch activity.state {
        case .waiting: return String(localized: "\(name) is waiting for you")
        case .running: return String(localized: "\(name) is working")
        case .done: return String(localized: "\(name) finished")
        case .error: return String(localized: "\(name) failed")
        }
    }

    /// Compact time since a change: "now", "5 min", "2 h".
    static func age(since date: Date, now: Date) -> String {
        let interval = now.timeIntervalSince(date)
        if interval < 60 { return String(localized: "now", comment: "Something happened less than a minute ago") }
        return span(interval)
    }

    /// A length of time in its largest unit: "5 min", "2 h", "3 d".
    static func span(_ interval: TimeInterval) -> String {
        let minutes = max(1, Int(interval / 60))
        if minutes < 60 { return String(localized: "\(minutes) min", comment: "A number of minutes") }
        if minutes < 48 * 60 { return String(localized: "\(minutes / 60) h", comment: "A number of hours") }
        return String(localized: "\(minutes / (24 * 60)) d", comment: "A number of days")
    }

    static func percent(_ value: Double) -> String {
        (value / 100).formatted(.percent.precision(.fractionLength(0)))
    }

    /// Modules write English labels; the common ones are shown translated.
    static func localizedLabel(_ label: String) -> String {
        switch label.lowercased() {
        case "session": return String(localized: "Session", comment: "A 5-hour plan limit window")
        case "weekly": return String(localized: "Weekly", comment: "A 7-day plan limit window")
        case "limit": return String(localized: "Limit", comment: "A plan limit with no known window")
        case "daily": return String(localized: "Daily", comment: "A one-day plan limit window")
        case "monthly": return String(localized: "Monthly", comment: "A monthly plan limit window")
        case "credits": return String(localized: "Credits", comment: "Credits of a plan or account")
        default: return label
        }
    }
}
