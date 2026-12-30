//
//  HeadphoneNoticeView.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import SwiftUI

/// Beside the closed notch: which headphones on one side, their battery on
/// the other. Both sides are as wide, so the middle stays under the hardware.
struct HeadphoneNoticeView: View {
    static let sideWidth: CGFloat = 104

    let notice: HeadphoneNotice
    let notchWidth: CGFloat
    let height: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: notice.symbol)
                    .font(.system(size: 13, weight: .medium))
                Text(verbatim: notice.name)
                    .font(.system(size: 11, weight: .medium))
                    .truncationMode(.tail)
            }
            .frame(width: Self.sideWidth, alignment: .leading)
            Color.clear.frame(width: notchWidth)
            HStack(spacing: 8) {
                if let level = notice.playing { reading(level, symbol: nil) }
                if let level = notice.chargingCase { reading(level, symbol: "airpods.chargingcase.fill") }
            }
            .frame(width: Self.sideWidth, alignment: .trailing)
        }
        .lineLimit(1)
        .foregroundStyle(.white)
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.description(of: notice))
    }

    private func reading(_ level: Int, symbol: String?) -> some View {
        HStack(spacing: 3) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 10))
                    .foregroundStyle(AgentStyle.secondaryText)
            }
            Text(AgentStyle.percent(Double(level)))
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                .foregroundStyle(level <= 10 ? AgentTint.failed.color : level <= 20 ? AgentTint.waiting.color : symbol == nil ? AgentTint.finished.color : .white)
        }
        .fixedSize()
    }

    static func description(of notice: HeadphoneNotice) -> String {
        var parts = [notice.name]
        for (key, name) in [
            ("Left", String(localized: "Left earbud")), ("Right", String(localized: "Right earbud")),
            ("Main", String(localized: "Battery")), ("Case", String(localized: "Charging case")),
        ] {
            if let level = notice.levels[key] { parts.append("\(name) \(AgentStyle.percent(Double(level)))") }
        }
        return parts.joined(separator: ", ")
    }
}
