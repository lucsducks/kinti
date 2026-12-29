//
//  NotchCard.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Something that comes down from the notch on its own, small, with a button
//  or two. It takes the whole shape until it is answered or folds away.
//

import SwiftUI

enum NotchCard: Equatable, Identifiable {
    case meeting(MeetingNotice)
    case ringing(CountdownCenter.Ringing)
    case quickNote

    var id: String {
        switch self {
        case .meeting(let notice): "meeting-\(notice.id)"
        case .ringing(let ringing): "ringing-\(ringing.countdown.id)"
        case .quickNote: "quick-note"
        }
    }

    static let contentHeight: CGFloat = 54
    static let radii: (top: CGFloat, bottom: CGFloat) = (8, 20)

    func size(closedHeight: CGFloat) -> CGSize {
        let width: CGFloat = switch self {
        case .meeting: 372
        case .ringing: 400
        case .quickNote: 460
        }
        return CGSize(width: width, height: closedHeight + Self.contentHeight)
    }
}

struct NotchCardView: View {
    let card: NotchCard

    var body: some View {
        Group {
            switch card {
            case .meeting(let notice): MeetingCard(notice: notice)
            case .ringing(let ringing): RingingCard(ringing: ringing)
            // The field is in a panel on top, see QuickNoteController.
            case .quickNote: Color.clear
            }
        }
        .padding(.horizontal, NotchCard.radii.top + 14)
        .padding(.bottom, 12)
        .frame(height: NotchCard.contentHeight, alignment: .center)
    }
}

/// A title and a line below it, with a colored edge, and buttons.
struct NotchCardRow<Buttons: View>: View {
    let tint: Color
    let title: String
    let detail: String
    @ViewBuilder let buttons: Buttons

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                Capsule()
                    .fill(tint)
                    .frame(width: 3, height: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .help(title)
                    Text(detail)
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(AgentStyle.secondaryText)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .notchEntrance()
            HStack(spacing: 8) { buttons }
                .fixedSize()
                .notchEntrance(step: 1)
        }
    }
}

struct NotchButtonStyle: ButtonStyle {
    var isProminent = false

    func makeBody(configuration: Configuration) -> some View {
        NotchButtonBody(configuration: configuration, isProminent: isProminent)
    }
}

private struct NotchButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let isProminent: Bool
    @State private var isHovering = false

    var body: some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(isProminent ? .black : .white)
            .padding(.horizontal, 13)
            .frame(height: 28)
            .background(isProminent ? AgentTint.finished.color : .white.opacity(0.16), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(RoundedRectangle(cornerRadius: 9))
            .brightness(isHovering ? 0.08 : 0)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onHover { isHovering = $0 }
    }
}

private struct MeetingCard: View {
    let notice: MeetingNotice

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            NotchCardRow(
                tint: AgentTint.working.color,
                title: notice.title.isEmpty ? String(localized: "Meeting") : notice.title,
                detail: "\(notice.timing(now: max(context.date, .now))) · \(notice.link.provider.displayName)"
            ) {
                Button("Join") { MeetingNotifier.shared.join(notice) }
                    .buttonStyle(NotchButtonStyle(isProminent: true))
                    .accessibilityLabel("Join \(notice.link.provider.displayName) meeting")
            }
        }
        .accessibilityAction(.escape) { MeetingNotifier.shared.dismiss() }
        .onAppear {
            NotchAnnouncement.post("\(notice.title), \(notice.timing(now: .now)), \(notice.link.provider.displayName)")
        }
    }
}

/// Reads something out when VoiceOver is on.
enum NotchAnnouncement {
    @MainActor
    static func post(_ text: String, priority: NSAccessibilityPriorityLevel = .high) {
        NSAccessibility.post(
            element: NSApplication.shared,
            notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: priority.rawValue]
        )
    }
}
