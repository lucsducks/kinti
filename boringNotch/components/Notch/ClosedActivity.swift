//
//  ClosedActivity.swift
//  boringNotch
//
//  What stays beside the closed notch for as long as it lasts. There is only
//  ever one: whoever waits for an answer goes before what comes soon, and
//  that before what is only nice to know. The rest is in the open notch.
//
//  Notices, the volume and cards are not activities. They come and go, see
//  `NoticeQueue`.
//

import AppKit

enum ClosedActivity: Identifiable, Equatable {
    /// A module waiting for Allow / Deny, and how many requests there are.
    case approval(ApprovalRequest, pending: Int)
    /// Agents waiting for the user.
    case waiting([AgentActivity])
    /// One that starts in a few minutes.
    case meeting(MeetingNotice)
    /// A timer, or an alarm about to go off.
    case countdown(Countdown)
    /// Agents at work.
    case working([AgentActivity])
    case music

    var id: String {
        switch self {
        case .approval(let request, _): "approval-\(request.id)"
        case .waiting: "waiting"
        case .meeting(let meeting): "meeting-\(meeting.id)"
        case .countdown(let countdown): "countdown-\(countdown.id)"
        case .working: "working"
        case .music: "music"
        }
    }

    static func first(
        approvals: [ApprovalRequest] = [], waiting: [AgentActivity] = [], meeting: MeetingNotice? = nil,
        countdown: Countdown? = nil, working: [AgentActivity] = [], hasMusic: Bool = false
    ) -> ClosedActivity? {
        if let request = approvals.first { return .approval(request, pending: approvals.count) }
        if !waiting.isEmpty { return .waiting(waiting) }
        if let meeting { return .meeting(meeting) }
        if let countdown { return .countdown(countdown) }
        if !working.isEmpty { return .working(working) }
        return hasMusic ? .music : nil
    }

    /// The light along the edge. Music has its own, see `MusicManager.contour`.
    var contour: ContourStyle? {
        switch self {
        case .approval, .waiting: .waiting
        case .meeting(let meeting):
            ContourStyle(light: .progress(.approach(to: meeting.start, over: MeetingNotifier.approach)), colors: [.white])
        case .countdown(let countdown):
            ContourStyle(
                light: .progress(.countdown(countdown)),
                colors: [countdown.isPaused ? NSColor.white.withAlphaComponent(0.5) : ContourStyle.blue]
            )
        case .working: .working
        case .music: nil
        }
    }
}
