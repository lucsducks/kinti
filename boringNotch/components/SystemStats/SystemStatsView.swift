//
//  SystemStatsView.swift
//  boringNotch
//
//  The Stats tab: CPU and memory gauges.
//

import AppKit
import SwiftUI

struct SystemStatsView: View {
    @ObservedObject private var stats = SystemStatsManager.shared

    var body: some View {
        HStack(spacing: 40) {
            StatGauge(
                title: "CPU",
                icon: "cpu",
                fraction: stats.cpuUsage,
                detail: String(localized: "\(ProcessInfo.processInfo.activeProcessorCount) cores",
                              comment: "System stats: number of processor cores shown under the CPU gauge")
            )
            StatGauge(
                title: "Memory",
                icon: "memorychip",
                fraction: stats.memory?.fraction,
                detail: stats.memory.map {
                    let used = ByteCountFormatter.string(fromByteCount: Int64($0.used), countStyle: .memory)
                    let total = ByteCountFormatter.string(fromByteCount: Int64($0.total), countStyle: .memory)
                    return "\(used) / \(total)"
                }
            )
        }
        .fixedSize()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: Self.openActivityMonitor)
        .help("Open Activity Monitor")
        .task { await stats.observeWhileVisible() }
    }

    static func openActivityMonitor() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}

private struct StatGauge: View {
    let title: LocalizedStringKey
    let icon: String
    /// nil while the first reading is still being measured.
    let fraction: Double?
    let detail: String?
    /// What the ring draws. Follows `fraction`, but only animates big moves.
    @State private var ringFraction: Double = 0

    /// Smaller changes jump instead of animating. Every animation frame lays
    /// out the whole notch window, and animating the small jitter on each
    /// half-second update cost about 12% CPU while the tab was open.
    private static let animationThreshold = 0.05

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.12), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: ringFraction)
                    .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 2) {
                    Image(systemName: icon)
                        .font(.system(size: 12))
                        .foregroundStyle(AgentStyle.secondaryText)
                    Text(fraction.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "–")
                        .font(.system(size: 15, weight: .semibold).monospacedDigit())
                        .contentTransition(.numericText())
                        .frame(width: 56)
                }
            }
            .frame(width: 76, height: 76)
            .onChange(of: fraction ?? 0, initial: true) { _, new in
                if abs(new - ringFraction) >= Self.animationThreshold {
                    withAnimation(NotchMotion.change) { ringFraction = new }
                } else {
                    ringFraction = new
                }
            }

            VStack(spacing: 1) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Text(detail ?? " ")
                    .font(.system(size: 12).monospacedDigit())
                    .frame(width: 130)
                    .foregroundStyle(AgentStyle.secondaryText)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    /// Work for the Mac, not for the person: it needs no other color.
    private var tint: Color { .white }
}
