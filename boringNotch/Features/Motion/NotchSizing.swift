//
//  NotchSizing.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  How large the open notch is for what it shows. All sections are as tall,
//  so the bar below them never moves; only the width follows the content.
//

import Foundation

enum NotchSizing {
    static let openHeight = openNotchSize.height
    static let minimumHeaderHeight: CGFloat = 32
    /// Between the visible edge and the content.
    static let sidePadding: CGFloat = 20
    static let bottomPadding: CGFloat = 8
    /// The name of a section and its action need this much beside the hardware's notch.
    static let headerSideWidth: CGFloat = 78
    /// `closedNotchSize` is this much wider than the hardware's notch.
    private static let notchSlack: CGFloat = 4

    static func headerHeight(closedHeight: CGFloat) -> CGFloat { max(minimumHeaderHeight, closedHeight) }

    /// Between the straight edges, which is how wide it looks.
    static func visibleWidth(_ section: NotchViews, closedNotchWidth: CGFloat) -> CGFloat {
        let wanted: CGFloat = switch section {
        case .home, .agents, .shelf, .stats, .timer: 420
        case .today, .notes: 380
        }
        return max(wanted, (closedNotchWidth - notchSlack + 2 * (headerSideWidth + sidePadding)).rounded(.up))
    }

    static func contentWidth(_ section: NotchViews, closedNotchWidth: CGFloat) -> CGFloat {
        visibleWidth(section, closedNotchWidth: closedNotchWidth) - 2 * sidePadding
    }

    /// Of the shape, with the curves at its upper corners.
    static func openSize(_ section: NotchViews, closedNotchWidth: CGFloat) -> CGSize {
        CGSize(width: visibleWidth(section, closedNotchWidth: closedNotchWidth) + 2 * cornerRadiusInsets.opened.top, height: openHeight)
    }

    /// Of what is below the header.
    static func contentHeight(closedHeight: CGFloat) -> CGFloat {
        openHeight - headerHeight(closedHeight: closedHeight) - bottomPadding
    }
}

/// The bar with the sections, below the open notch.
enum SectionBarMetrics {
    static let gap: CGFloat = 10
    static let buttonSize = CGSize(width: 38, height: 28)
    static let spacing: CGFloat = 2
    static let padding: CGFloat = 4
    static let height: CGFloat = buttonSize.height + 2 * padding
    /// How far it goes below the panel.
    static let reach: CGFloat = gap + height

    static func size(buttons: Int) -> CGSize {
        guard buttons > 0 else { return .zero }
        return CGSize(
            width: CGFloat(buttons) * buttonSize.width + CGFloat(buttons - 1) * spacing + 2 * padding, height: height
        )
    }
}
