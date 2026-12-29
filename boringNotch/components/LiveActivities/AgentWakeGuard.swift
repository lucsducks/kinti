//
//  AgentWakeGuard.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Keeps the Mac from falling asleep on its own while a coding agent works.
//  The display may still turn off, and closing the lid still sleeps: only
//  idle sleep is prevented. It lets go as soon as nobody works, when an agent
//  has given no sign of life for a while, when the battery runs low, and when
//  the app quits.
//

import Defaults
import Foundation
import IOKit.ps
import IOKit.pwr_mgt

extension Defaults.Keys {
    static let agentsKeepMacAwake = Key<Bool>("agentsKeepMacAwake", default: false)
    /// On battery, below this percentage the Mac may sleep again.
    static let agentsKeepMacAwakeMinimumBattery = Key<Int>("agentsKeepMacAwakeMinimumBattery", default: 20)
}

struct PowerReading: Equatable, Sendable {
    var isOnBattery: Bool
    /// Zero to one hundred.
    var batteryLevel: Int

    static let plugged = PowerReading(isOnBattery: false, batteryLevel: 100)

    /// Macs without a battery count as plugged in.
    static func current() -> PowerReading {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let kind = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?,
              kind == kIOPSBatteryPowerValue,
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return .plugged }
        for source in sources {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let level = details[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = details[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            return PowerReading(isOnBattery: true, batteryLevel: level * 100 / maximum)
        }
        return .plugged
    }
}

enum AgentWakeRules {
    /// Agents tell at most once a minute, and only between tools: a long build
    /// is silent. Past this they are taken for gone.
    static let maximumSilence: TimeInterval = 30 * 60
    /// Their work happens on a server, which does not care if this Mac sleeps.
    static let remoteSources: Set<String> = ["github", "gitlab"]

    static func isWorking(_ activity: AgentActivity, now: Date) -> Bool {
        guard activity.state == .running,
              !remoteSources.contains(AgentProviderCatalog.canonicalID(for: activity.source)) else { return false }
        let silence = now.timeIntervalSince(activity.lastSignOfLife)
        return silence >= -60 && silence <= maximumSilence
    }

    static func allows(_ power: PowerReading, minimumBattery: Int) -> Bool {
        !power.isOnBattery || power.batteryLevel >= minimumBattery
    }
}

/// The system's side of it, so that tests need not keep the Mac awake.
@MainActor
protocol SleepPreventing: AnyObject {
    func begin(reason: String) -> Bool
    func end()
}

@MainActor
final class IdleSleepAssertion: SleepPreventing {
    private var id: IOPMAssertionID?

    func begin(reason: String) -> Bool {
        guard id == nil else { return true }
        var created = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertPreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason as CFString, &created
        )
        guard result == kIOReturnSuccess else { return false }
        id = created
        return true
    }

    func end() {
        guard let id else { return }
        IOPMAssertionRelease(id)
        self.id = nil
    }
}

@MainActor
final class AgentWakeGuard: ObservableObject {
    static let shared = AgentWakeGuard()

    @Published private(set) var isKeepingAwake = false

    private let assertion: SleepPreventing
    private let power: () -> PowerReading
    private let settings: () -> (isEnabled: Bool, minimumBattery: Int)

    init(
        assertion: SleepPreventing = IdleSleepAssertion(),
        power: @escaping () -> PowerReading = PowerReading.current,
        settings: @escaping () -> (isEnabled: Bool, minimumBattery: Int) = {
            (Defaults[.agentsKeepMacAwake], Defaults[.agentsKeepMacAwakeMinimumBattery])
        }
    ) {
        self.assertion = assertion
        self.power = power
        self.settings = settings
    }

    /// Called with every reading of the feed, which happens every few seconds
    /// while it is on. The battery is only looked at when an agent works.
    func update(_ activities: [AgentActivity], now: Date = Date()) {
        let settings = settings()
        let shouldHold = settings.isEnabled
            && activities.contains { AgentWakeRules.isWorking($0, now: now) }
            && AgentWakeRules.allows(power(), minimumBattery: settings.minimumBattery)
        guard shouldHold != isKeepingAwake else { return }
        if shouldHold {
            isKeepingAwake = assertion.begin(reason: "Kinti: a coding agent is working")
        } else {
            release()
        }
    }

    func release() {
        assertion.end()
        if isKeepingAwake { isKeepingAwake = false }
    }
}
