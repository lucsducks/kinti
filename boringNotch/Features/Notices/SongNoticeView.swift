//
//  SongNoticeView.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  When the song changes the closed notch comes down for a moment with its
//  title and artist.
//

import SwiftUI

enum SongNoticeMetrics {
    static let rowHeight: CGFloat = 28
    /// Of the shape, with the curves at its upper corners.
    static let width: CGFloat = 300 + 2 * AgentPillMetrics.edgeCurve
    static let padding: CGFloat = 18
}

/// The cover and the bars, as far apart as the notch is wide now.
struct MusicPill<Cover: View, Bars: View>: View {
    @EnvironmentObject private var vm: BoringViewModel
    @Environment(\.closedNotchMinimumWidth) private var minimumWidth
    let height: CGFloat
    @ViewBuilder let cover: Cover
    @ViewBuilder let bars: Bars

    var body: some View {
        NotchPill(metrics: AgentPillMetrics(closedNotchWidth: vm.closedNotchSize.width, minimumWidth: minimumWidth), height: height) {
            cover
        } right: {
            bars
        }
    }
}

struct SongNoticeRow: View {
    @ObservedObject private var musicManager = MusicManager.shared

    var body: some View {
        HStack(spacing: 10) {
            Text(verbatim: musicManager.songTitle)
                .fontWeight(.semibold)
                .foregroundStyle(.white)
                .layoutPriority(1)
            Spacer(minLength: 0)
            Text(verbatim: musicManager.artistName)
                .foregroundStyle(AgentStyle.secondaryText)
        }
        .font(.system(size: 12.5))
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Adds the song as a row of its own under the closed notch.
    func songNotice(isShown: Bool) -> some View { modifier(SongNotice(isShown: isShown)) }
}

private struct SongNotice: ViewModifier {
    @Environment(\.closedNotchMinimumWidth) private var minimumWidth
    let isShown: Bool

    func body(content: Content) -> some View {
        content
            .environment(\.closedNotchMinimumWidth, isShown ? SongNoticeMetrics.width : minimumWidth)
            .frame(minWidth: isShown ? SongNoticeMetrics.width - 2 * AgentPillMetrics.edgePadding : nil)
            .padding(.bottom, isShown ? SongNoticeMetrics.rowHeight : 0)
            .overlay(alignment: .bottom) {
                if isShown {
                    SongNoticeRow()
                        .padding(.horizontal, SongNoticeMetrics.padding + AgentPillMetrics.edgeCurve - AgentPillMetrics.edgePadding)
                        .frame(height: SongNoticeMetrics.rowHeight, alignment: .top)
                        .notchEntrance()
                        .notchExit()
                }
            }
    }
}
