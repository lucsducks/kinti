//
//  MicrophoneMute.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Mutes the default input device for every app. Only the device's mute switch
//  or level is changed: no sound is captured, and no permission is needed.
//
//  Whatever was muted here is given back: when the default device changes, when
//  the app quits, and at the next launch if it did not get to quit.
//

import Defaults
import Foundation

extension Defaults.Keys {
    static let showMicrophoneButton = Key<Bool>("showMicrophoneButton", default: false)
    /// Devices muted by the app, by id, with the level to restore, or -1 for
    /// those that have a mute switch.
    static let mutedMicrophones = Key<[String: Double]>("mutedMicrophones", default: [:])
}

/// What the app needs of the audio system; tests use a made-up one.
@MainActor
protocol InputDevices: AnyObject {
    /// Called on the main thread after anything changed.
    var onChange: (() -> Void)? { get set }
    func start()
    var defaultDevice: String? { get }
    func exists(_ device: String) -> Bool
    /// Nil when the device has no mute switch that can be used.
    func isMuted(_ device: String) -> Bool?
    func setMuted(_ muted: Bool, _ device: String) -> Bool
    /// Zero to one; nil when the level cannot be changed.
    func level(of device: String) -> Double?
    func setLevel(_ level: Double, _ device: String) -> Bool
}

@MainActor
final class MicrophoneMute: ObservableObject {
    static let shared = MicrophoneMute(devices: CoreAudioInputDevices())

    /// Level given back when nobody knows the one before.
    static let fallbackLevel = 0.75
    private static let hasSwitch = -1.0

    /// Whether the default input is silent, no matter who did it.
    @Published private(set) var isMuted = false
    /// False without an input device, or with one that allows neither way.
    @Published private(set) var isAvailable = false

    private let devices: InputDevices
    private let load: () -> [String: Double]
    private let save: ([String: Double]) -> Void
    private var held: [String: Double] { didSet { if held != oldValue { save(held) } } }
    private var current: String?
    private var isChanging = false
    private var hasStarted = false

    init(
        devices: InputDevices,
        load: @escaping () -> [String: Double] = { Defaults[.mutedMicrophones] },
        save: @escaping ([String: Double]) -> Void = { Defaults[.mutedMicrophones] = $0 }
    ) {
        self.devices = devices
        self.load = load
        self.save = save
        held = [:]
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        held = load()
        // Left over from a run that did not end well.
        restoreAll()
        devices.onChange = { [weak self] in self?.refresh() }
        devices.start()
        refresh()
    }

    func toggle() {
        guard hasStarted, let device = devices.defaultDevice else { return }
        change {
            if isSilent(device) { unmute(device) } else { mute(device) }
        }
        refresh()
    }

    /// Before quitting: nobody stays muted without the app that shows it.
    func stop() {
        guard hasStarted else { return }
        change { restoreAll() }
        devices.onChange = nil
        hasStarted = false
        isMuted = false
    }

    // MARK: - Following the system

    private func refresh() {
        guard hasStarted, !isChanging else { return }
        let device = devices.defaultDevice
        change {
            let wasOurs = current.map { held[$0] != nil } ?? false
            if let device, device != current, wasOurs {
                // Muted means the microphone in use, also after switching it.
                if !isSilent(device) { mute(device) }
            }
            for other in held.keys where other != device { restore(other) }
            // Someone turned it back on elsewhere: it is no longer ours.
            if let device, held[device] != nil, !isSilent(device) { held[device] = nil }
        }
        current = device
        let silent = device.map(isSilent) ?? false
        if silent != isMuted { isMuted = silent }
        let available = device.map { devices.isMuted($0) != nil || devices.level(of: $0) != nil } ?? false
        if available != isAvailable { isAvailable = available }
    }

    /// Our own changes come back as notifications.
    private func change(_ body: () -> Void) {
        let wasChanging = isChanging
        isChanging = true
        body()
        isChanging = wasChanging
    }

    private func isSilent(_ device: String) -> Bool {
        devices.isMuted(device) == true || devices.level(of: device) == 0
    }

    private func mute(_ device: String) {
        if devices.isMuted(device) != nil, devices.setMuted(true, device), devices.isMuted(device) == true {
            held[device] = Self.hasSwitch
        } else if let level = devices.level(of: device), level > 0 {
            // Written down first, in case the app is gone right after.
            held[device] = level
            if !devices.setLevel(0, device) || devices.level(of: device) != 0 {
                held[device] = nil
                _ = devices.setLevel(level, device)
            }
        }
    }

    private func unmute(_ device: String) {
        let level = held[device]
        if devices.isMuted(device) == true { _ = devices.setMuted(false, device) }
        if devices.level(of: device) == 0 {
            _ = devices.setLevel(level.flatMap { $0 > 0 ? $0 : nil } ?? Self.fallbackLevel, device)
        }
        held[device] = nil
    }

    /// Gives one device back as it was. One that is unplugged stays noted
    /// until it returns.
    private func restore(_ device: String) {
        guard let level = held[device], devices.exists(device) else { return }
        if level < 0 {
            if devices.isMuted(device) == true { _ = devices.setMuted(false, device) }
        } else if devices.level(of: device) == 0 {
            _ = devices.setLevel(level, device)
        }
        held[device] = nil
    }

    private func restoreAll() {
        for device in held.keys { restore(device) }
    }
}
