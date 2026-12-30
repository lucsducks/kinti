//
//  NotchSizing.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  How large the open notch is for what it shows. The width stays the same
//  for all tabs, so they never move; only the height follows the content.
//

import Foundation

enum NotchSizing {
    /// What the open notch shows below its header.
    enum Section: Equatable {
        case home
        case agents(activities: Int, limits: Int)
        case shelf(isEmpty: Bool)
        case notes(count: Int)
        case stats
        case timer(rows: Int)
    }

    static let headerHeight: CGFloat = 38
    static let headerSpacing: CGFloat = 6
    /// The header reaches further out than the content, for the tabs need the room.
    static let headerPadding: CGFloat = cornerRadiusInsets.opened.top + 4
    static let headerContentWidth: CGFloat = openNotchSize.width - 2 * headerPadding
    /// Room for the content when the notch is as tall as it gets.
    static let maximumContentHeight = contentHeight(forTotal: openNotchSize.height, header: headerHeight)

    static func headerHeight(closedHeight: CGFloat) -> CGFloat { max(headerHeight, closedHeight) }

    private static func contentHeight(forTotal total: CGFloat, header: CGFloat) -> CGFloat {
        total - header - headerSpacing - openNotchContentPadding
    }

    /// Of the content, without header and padding.
    static func contentHeight(_ section: Section, closedHeight: CGFloat = headerHeight) -> CGFloat {
        let wanted: CGFloat = switch section {
        case .home: maximumContentHeight
        case .agents(let activities, let limits):
            // A list with nothing in it says so in two lines.
            max(rows(activities, height: 22.5, spacing: 0, empty: 58), rows(limits, height: 23, spacing: 10, empty: 58))
        case .shelf(let isEmpty): isEmpty ? 84 : maximumContentHeight
        case .notes(let count):
            NotesTabView.titleHeight + (count == 0 ? 58 : CGFloat(min(count, 4)) * NoteRow.height)
        case .stats: 112
        case .timer(let rows):
            21 + 28 + (rows == 0 ? 0 : 8 + CGFloat(min(rows, TimerPanel.visibleRows)) * CountdownRow.height)
        }
        let available = contentHeight(forTotal: openNotchSize.height, header: headerHeight(closedHeight: closedHeight))
        return min(wanted, available)
    }

    /// A title and rows below it.
    static func rows(_ count: Int, height: CGFloat, spacing: CGFloat, empty: CGFloat) -> CGFloat {
        let title: CGFloat = 21
        return title + (count == 0 ? empty : CGFloat(count) * height + CGFloat(count - 1) * spacing)
    }

    static func openHeight(_ section: Section, closedHeight: CGFloat) -> CGFloat {
        headerHeight(closedHeight: closedHeight) + headerSpacing
            + contentHeight(section, closedHeight: closedHeight) + openNotchContentPadding
    }
}
