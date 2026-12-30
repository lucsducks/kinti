//
//  AgentNoticeView.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  The line that comes down under the closed notch when an agent finishes,
//  waits, fails, asks for permission or nears a limit: "Claude finished ·
//  my-app · now".
//

import AppKit
import SwiftUI

/// Wording of a notice.
struct AgentNoticeText: Equatable {
    let headline: String
    let detail: String
    let time: String

    init(_ notice: AgentNotice) {
        let first = notice.events[0]
        let name = AgentActivity.displayName(for: first.source)
        let count = notice.events.count
        time = String(localized: "now", comment: "Something happened less than a minute ago")

        if count > 1, let kind = notice.sharedKind {
            switch kind {
            case .permission: headline = String(localized: "\(count) agents ask for permission")
            case .waiting: headline = String(localized: "\(count) agents are waiting for you")
            case .failed: headline = String(localized: "\(count) agents failed")
            case .limit: headline = String(localized: "\(count) limits nearly used up")
            case .finished: headline = String(localized: "\(count) agents finished")
            }
            detail = kind == .limit
                ? notice.events.map { AgentActivity.displayName(for: $0.source) }.joined(separator: ", ")
                : notice.projects.joined(separator: ", ")
            return
        }

        let subject: String
        switch first.kind {
        case .permission:
            headline = String(localized: "\(name) asks for permission")
            subject = first.project
        case .waiting:
            headline = String(localized: "\(name) is waiting for you")
            subject = first.project
        case .failed:
            headline = String(localized: "\(name) failed")
            subject = first.project
        case .finished:
            headline = String(localized: "\(name) finished")
            subject = first.project
        case .limit:
            headline = "\(name) · \(AgentStyle.localizedLabel(first.label))"
            subject = String(localized: "\(AgentStyle.percent(first.usedPercent)) used", comment: "How much of a plan limit is used; the placeholder is a percentage")
        }
        detail = count > 1 ? String(localized: "\(subject) and \(count - 1) more", comment: "A project name and how many other agent events there are") : subject
    }
}

enum AgentNoticeMetrics {
    static let rowHeight: CGFloat = 32
    static let fontSize: CGFloat = 12
    static let spacing: CGFloat = 8
    static let dotSize: CGFloat = 7
    static let horizontalPadding: CGFloat = 20
    static let minimumWidth: CGFloat = 290
    static let maximumWidth: CGFloat = 420

    /// As wide as the text needs, within reason. The drawn shape and the area
    /// that reacts to the pointer both get this width.
    static func width(for text: AgentNoticeText, pillWidth: CGFloat) -> CGFloat {
        let content = measure(text.headline, .semibold) + measure(text.detail, .regular) + measure(text.time, .regular)
            + dotSize + 4 * spacing + 2 * horizontalPadding + 4
        return max(pillWidth, min(max(content.rounded(.up), minimumWidth), maximumWidth))
    }

    private static func measure(_ text: String, _ weight: NSFont.Weight) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: fontSize, weight: weight)]).width
    }
}

struct AgentNoticeRow: View {
    let notice: AgentNotice

    var body: some View {
        let text = AgentNoticeText(notice)
        HStack(spacing: AgentNoticeMetrics.spacing) {
            Circle()
                .fill(AgentTint(notice.events[0].kind).color)
                .frame(width: AgentNoticeMetrics.dotSize, height: AgentNoticeMetrics.dotSize)
            Text(text.headline)
                .fontWeight(.semibold)
                .foregroundStyle(.white)
                .fixedSize()
            Text(text.detail)
                .foregroundStyle(AgentStyle.secondaryText)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            Text(text.time)
                .foregroundStyle(AgentStyle.secondaryText)
                .fixedSize()
        }
        .font(.system(size: AgentNoticeMetrics.fontSize))
        .lineLimit(1)
        .padding(.bottom, 5)
        .accessibilityElement(children: .combine)
        .onAppear { announce(text) }
        .onChange(of: text) { _, text in announce(text) }
    }

    private func announce(_ text: AgentNoticeText) {
        NSAccessibility.post(
            element: NSApplication.shared,
            notification: .announcementRequested,
            userInfo: [
                .announcement: "\(text.headline), \(text.detail)",
                .priority: NSAccessibilityPriorityLevel.medium.rawValue
            ]
        )
    }
}

extension View {
    /// Adds the notice as a row of its own under the closed notch.
    /// - Parameter width: Total width of the notch meanwhile, including the
    ///   padding ContentView adds.
    func agentNotice(_ notice: AgentNotice?, width: CGFloat) -> some View {
        modifier(AgentNoticeModifier(notice: notice, width: width))
    }
}

private struct AgentNoticeModifier: ViewModifier {
    @Environment(\.closedNotchMinimumWidth) private var minimumWidth
    let notice: AgentNotice?
    let width: CGFloat

    func body(content: Content) -> some View {
        let inset = AgentNoticeMetrics.horizontalPadding - AgentPillMetrics.edgePadding
        content
            .environment(\.closedNotchMinimumWidth, notice == nil ? minimumWidth : width)
            .frame(minWidth: notice == nil ? nil : width - 2 * AgentPillMetrics.edgePadding)
            .padding(.bottom, notice == nil ? 0 : AgentNoticeMetrics.rowHeight)
            .overlay(alignment: .bottom) {
                if let notice {
                    AgentNoticeRow(notice: notice)
                        .padding(.horizontal, inset)
                        .frame(height: AgentNoticeMetrics.rowHeight)
                        .notchEntrance()
                        .notchExit()
                }
            }
    }
}
