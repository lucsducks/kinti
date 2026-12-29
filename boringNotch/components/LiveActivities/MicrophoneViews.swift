//
//  MicrophoneViews.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import Defaults
import KeyboardShortcuts
import SwiftUI

extension KeyboardShortcuts.Name {
    /// No shortcut until the person picks one.
    static let toggleMicrophone = Self("toggleMicrophone")
}

/// Button in the open notch. While muted it shows even if it is turned off in
/// Settings, so that there is always a way back.
struct MicrophoneButton: View {
    @ObservedObject var microphone = MicrophoneMute.shared
    @Default(.showMicrophoneButton) private var isShown

    var body: some View {
        if microphone.isMuted || (isShown && microphone.isAvailable) {
            Button {
                microphone.toggle()
            } label: {
                Capsule()
                    .fill(microphone.isMuted ? AgentTint.failed.color : .black)
                    .frame(width: 30, height: microphone.isMuted ? 22 : 30)
                    .overlay {
                        Image(systemName: microphone.isMuted ? "mic.slash.fill" : "mic.fill")
                            .foregroundStyle(microphone.isMuted ? .black : .white)
                            .imageScale(microphone.isMuted ? .small : .medium)
                    }
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(microphone.isMuted ? "Turn the microphone on" : "Mute the microphone")
            .accessibilityLabel(microphone.isMuted ? "Turn the microphone on" : "Mute the microphone")
        }
    }
}

extension View {
    /// A red microphone hanging under the closed notch while it is muted.
    func microphoneIndicator(_ microphone: MicrophoneMute = .shared) -> some View {
        modifier(MicrophoneIndicator(microphone: microphone))
    }
}

private struct MicrophoneIndicator: ViewModifier {
    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject var microphone: MicrophoneMute
    @ObservedObject private var feed = AgentActivityFeedMonitor.shared

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if microphone.isMuted, vm.notchState == .closed {
                Image(systemName: "mic.slash.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 26, height: 15)
                    .background(AgentTint.failed.color, in: Capsule())
                    .padding(.top, vm.effectiveClosedNotchHeight + 3 + (feed.notice == nil ? 0 : AgentNoticeMetrics.rowHeight))
                    .allowsHitTesting(false)
                    .accessibilityLabel("Microphone muted")
            }
        }
    }
}
