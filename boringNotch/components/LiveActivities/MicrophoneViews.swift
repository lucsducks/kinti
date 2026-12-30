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

extension View {
    /// A small microphone hanging under the closed notch while it is muted.
    func microphoneIndicator(_ microphone: MicrophoneMute = .shared) -> some View {
        modifier(MicrophoneIndicator(microphone: microphone))
    }
}

private struct MicrophoneIndicator: ViewModifier {
    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject var microphone: MicrophoneMute
    @ObservedObject private var notices = NoticeQueue.shared

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if microphone.isMuted, vm.notchState == .closed {
                Image(systemName: "mic.slash.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 15)
                    .background(.black.opacity(0.82), in: Capsule())
                    .padding(.top, vm.effectiveClosedNotchHeight + 3 + (notices.current == .agents || notices.current == .song ? AgentNoticeMetrics.rowHeight : 0))
                    .allowsHitTesting(false)
                    .accessibilityLabel("Microphone muted")
            }
        }
    }
}
