//
//  MotionBudget.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Whether something may move without end now.
//

import AppKit
import Combine

@MainActor
final class MotionBudget: ObservableObject {
    enum Level: Equatable {
        case full
        /// Less motion was asked for, or the battery has to last.
        case still
        /// Nobody can see it.
        case paused
    }

    struct Conditions: Equatable {
        var reducesMotion = false
        var isLowPower = false
        /// nil without a battery.
        var battery: Double?
        var isPluggedIn = true
        var isLocked = false
        var isDisplayAsleep = false

        static let lowBattery = 20.0

        var level: Level {
            if isLocked || isDisplayAsleep { return .paused }
            if reducesMotion || isLowPower { return .still }
            if let battery, !isPluggedIn, battery <= Self.lowBattery { return .still }
            return .full
        }
    }

    static let shared = MotionBudget()

    @Published private(set) var level: Level
    private var conditions: Conditions
    private var cancellables = Set<AnyCancellable>()

    init(_ conditions: Conditions? = nil) {
        let start = conditions ?? Self.read()
        self.conditions = start
        level = start.level
        if conditions == nil { follow() }
    }

    private static func read() -> Conditions {
        let power = BatteryStatusViewModel.shared
        return Conditions(
            reducesMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
            isLowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
            // Zero is what a Mac without one reports, or one not asked yet.
            battery: power.levelBattery > 0 ? Double(power.levelBattery) : nil,
            isPluggedIn: power.isPluggedIn
        )
    }

    private func follow() {
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.screensDidSleepNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.change { $0.isDisplayAsleep = true } } }
            .store(in: &cancellables)
        workspace.publisher(for: NSWorkspace.screensDidWakeNotification)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.change { $0.isDisplayAsleep = false } } }
            .store(in: &cancellables)
        BoringViewCoordinator.shared.$isScreenLocked
            .sink { [weak self] isLocked in self?.change { $0.isLocked = isLocked } }
            .store(in: &cancellables)
        let power = BatteryStatusViewModel.shared
        Publishers.MergeMany(
            workspace.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification).map { _ in () }.eraseToAnyPublisher(),
            NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).map { _ in () }.eraseToAnyPublisher(),
            power.$levelBattery.map { _ in () }.eraseToAnyPublisher(),
            power.$isPluggedIn.map { _ in () }.eraseToAnyPublisher()
        )
        // After the published values have changed.
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in
            MainActor.assumeIsolated {
                let now = Self.read()
                self?.change {
                    $0.reducesMotion = now.reducesMotion
                    $0.isLowPower = now.isLowPower
                    $0.battery = now.battery
                    $0.isPluggedIn = now.isPluggedIn
                }
            }
        }
        .store(in: &cancellables)
    }

    func change(_ change: (inout Conditions) -> Void) {
        change(&conditions)
        if conditions.level != level { level = conditions.level }
    }

    /// For tests, which must not depend on the Mac they run on.
    func replace(_ conditions: Conditions) {
        cancellables = []
        change { $0 = conditions }
    }
}
