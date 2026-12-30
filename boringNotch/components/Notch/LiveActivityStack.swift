//
//  LiveActivityStack.swift
//  boringNotch
//
//  A browsable stack of closed-notch live activities, in the spirit of the
//  Dynamic Island / Lock Screen activity stack: the newest activity takes
//  the front, older ones sit behind it, and the user can swipe between them.
//
//  Transient activities (a notification) auto-expire and reveal whatever was
//  underneath (music), so an incoming message interrupts the now-playing
//  display for a beat and then hands it back on its own.
//

import Defaults
import SwiftUI

/// One entry in the closed-notch stack.
///
/// Deliberately excludes the momentary HUDs — volume/brightness OSD and the
/// battery pill. Those are interrupts, not activities: they take over for
/// ~1.5s and aren't something you'd want to swipe back to, which is also how
/// iOS separates them from live activities.
enum LiveActivityItem: Identifiable, Equatable {
    case notification(SystemNotification)
    /// A local coding agent that finished or is waiting for the user
    /// (AgentActivityFeedMonitor).
    case agent(AgentActivity)
    /// Two or more agents waiting for the user.
    case waitingAgents([AgentActivity])
    /// A module waiting for Allow / Deny, and how many requests there are.
    case approval(ApprovalRequest, pending: Int)
    /// A plan limit above the warning threshold.
    case quota(QuotaReading)
    case music
    /// A timer, or an alarm about to go off.
    case countdown(Countdown)

    var id: String {
        switch self {
        case .notification(let notification): "notification-\(notification.id)"
        case .agent(let activity): "agent-\(activity.id)"
        case .waitingAgents: "waiting-agents"
        case .approval(let request, _): "approval-\(request.id)"
        case .quota(let quota): "quota-\(quota.id)"
        case .music: "music"
        case .countdown(let countdown): "countdown-\(countdown.id)"
        }
    }

    /// The pill for entries that come from the agent feed.
    var agentPill: AgentPillContent? {
        switch self {
        case .agent(let activity): AgentPillContent(activity)
        case .waitingAgents(let activities): AgentPillContent(waiting: activities)
        case .approval(let request, let pending): AgentPillContent(request, pending: pending)
        case .quota(let quota): AgentPillContent(quota)
        case .notification, .music, .countdown: nil
        }
    }

    /// Entries for agents that need attention: those waiting share one, which
    /// says how many they are. At most a few, so the stack stays swipeable
    /// rather than a queue to dig through.
    static func agents(_ activities: [AgentActivity], limit: Int = 3) -> [LiveActivityItem] {
        let waiting = activities.filter { $0.state == .waiting }
        let others = activities.filter { $0.state != .waiting }
        let first: [LiveActivityItem] = waiting.count > 1 ? [.waitingAgents(waiting)] : waiting.map { .agent($0) }
        return Array((first + others.map { .agent($0) }).prefix(limit))
    }
}

/// Renders the selected activity with the others hinted behind it, and
/// handles swiping between them.
///
/// Takes its content via a closure so callers keep ownership of how each
/// activity draws — `MusicLiveActivity` depends on ContentView's namespace
/// and gesture state, and dragging it out here would be a much larger,
/// riskier change than this feature needs.
struct LiveActivityStack<Content: View>: View {
    let items: [LiveActivityItem]
    @Binding var index: Int
    @ViewBuilder let content: (LiveActivityItem) -> Content

    @State private var dragOffset: CGFloat = 0
    @State private var haptics: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var clampedIndex: Int { min(max(index, 0), max(items.count - 1, 0)) }

    var body: some View {
        ZStack {
            // No "card behind the card" depth cue here. A full-width shape
            // drawn behind the content is bisected by the black rectangle
            // that masks the physical notch cutout, so it renders as two
            // disembodied lines flanking the notch rather than as a stack.
            // The closed pill has no room for a page-dot row either, so the
            // stack stays discoverable by swiping rather than by ornament.
            if let item = items[safe: clampedIndex] {
                content(item)
                    .id(item.id)
                    .offset(x: dragOffset)
                    .transition(.asymmetric(
                        insertion: reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity),
                        removal: .opacity
                    ))
            }
        }
        .animation(NotchMotion.change, value: clampedIndex)
        .animation(NotchMotion.change, value: items.count)
        .contentShape(Rectangle())
        // minimumDistance keeps taps (open the notch) and the notch's own
        // vertical pan gestures working — this only claims deliberate
        // horizontal drags.
        .gesture(
            DragGesture(minimumDistance: 14)
                .onChanged { value in
                    guard items.count > 1, abs(value.translation.width) > abs(value.translation.height) else { return }
                    dragOffset = value.translation.width * 0.3
                }
                .onEnded { value in
                    dragOffset = 0
                    guard items.count > 1,
                          abs(value.translation.width) > abs(value.translation.height),
                          abs(value.translation.width) > 24
                    else { return }
                    move(by: value.translation.width < 0 ? 1 : -1)
                }
        )
        .sensoryFeedback(.alignment, trigger: haptics)
    }

    private func move(by delta: Int) {
        let next = clampedIndex + delta
        guard items.indices.contains(next) else { return }
        withAnimation(NotchMotion.change) { index = next }
        if Defaults[.enableHaptics] { haptics.toggle() }
    }
}

private extension Array {
    /// The stack's contents change out from under the selection (a
    /// notification expires, music stops), so every read is bounds-checked
    /// rather than trusting an index that was valid a frame ago.
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
