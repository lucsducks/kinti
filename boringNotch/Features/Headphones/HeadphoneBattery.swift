//
//  HeadphoneBattery.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Says how much battery Bluetooth headphones have when they connect, for a
//  moment. macOS tells when a device comes, and only then their battery is
//  asked for, a few times at most. Without an answer nothing is shown.
//

import Combine
import CoreAudio
import Defaults
import Foundation

extension Defaults.Keys {
    static let headphoneBatteryNotices = Key<Bool>("headphoneBatteryNotices", default: true)
}

struct HeadphoneDevice: Hashable {
    /// CoreAudio's, which starts with the Bluetooth address.
    let uid: String
    let name: String

    var address: String { String(uid.prefix(17)) }
}

struct HeadphoneNotice: Equatable {
    let name: String
    /// Percentages by "Left", "Right", "Main" and "Case", as far as known.
    let levels: [String: Int]

    /// What plays: the earbud that runs out first, or the whole headset.
    var playing: Int? { [levels["Left"], levels["Right"]].compactMap { $0 }.min() ?? levels["Main"] }
    var chargingCase: Int? { levels["Case"] }

    var symbol: String {
        AudioOutputDevice(id: 0, name: name, transportType: kAudioDeviceTransportTypeBluetooth).iconName
    }

    init?(name: String, levels: [String: Int]) {
        self.name = name
        self.levels = levels.filter { (0...100).contains($0.value) }
        guard playing != nil || chargingCase != nil else { return nil }
    }
}

/// Replaced by tests.
@MainActor
protocol HeadphoneDevices: AnyObject {
    var onChange: (() -> Void)? { get set }
    func start()
    func stop()
    /// The ones that play sound and are connected by Bluetooth.
    func connected() -> Set<HeadphoneDevice>
}

@MainActor
final class HeadphoneBattery: ObservableObject {
    static let shared = HeadphoneBattery(devices: CoreAudioHeadphones(), queue: .shared) { device in
        await XPCHelperClient.shared.headphoneBattery(name: device.name, address: device.address).mapValues(\.intValue)
    }

    static let duration: Duration = .seconds(4)
    /// The battery is known a little after the sound is.
    static let attempts: [Duration] = [.seconds(1.5), .seconds(2.5), .seconds(4)]
    /// Headphones that move between devices come and go.
    static let quietTime: TimeInterval = 5 * 60

    @Published private(set) var notice: HeadphoneNotice?

    private let devices: any HeadphoneDevices
    private let battery: (HeadphoneDevice) async -> [String: Int]
    private let sleep: (Duration) async -> Void
    private let queue: NoticeQueue
    private let duration: Duration
    private let now: () -> Date
    private var known: Set<HeadphoneDevice> = []
    private var announced: [String: Date] = [:]
    private var tasks: [HeadphoneDevice: Task<Void, Never>] = [:]
    private var setting: AnyCancellable?
    private var isRunning = false

    init(
        devices: any HeadphoneDevices, queue: NoticeQueue, duration: Duration = HeadphoneBattery.duration, now: @escaping () -> Date = { .now },
        sleep: @escaping (Duration) async -> Void = { try? await Task.sleep(for: $0) },
        battery: @escaping (HeadphoneDevice) async -> [String: Int]
    ) {
        self.devices = devices
        self.battery = battery
        self.sleep = sleep
        self.queue = queue
        self.duration = duration
        self.now = now
    }

    func followSetting() {
        guard setting == nil else { return }
        setting = Defaults.publisher(.headphoneBatteryNotices)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] change in
                MainActor.assumeIsolated { if change.newValue { self?.start() } else { self?.stop() } }
            }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        // Whoever is there already is not news.
        known = devices.connected()
        devices.onChange = { [weak self] in self?.update() }
        devices.start()
    }

    func stop() {
        isRunning = false
        devices.onChange = nil
        devices.stop()
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        queue.remove(.headphones)
        notice = nil
    }

    private func update() {
        let connected = devices.connected()
        for device in known.subtracting(connected) { tasks.removeValue(forKey: device)?.cancel() }
        for device in connected.subtracting(known) {
            if let last = announced[device.uid], now().timeIntervalSince(last) < Self.quietTime { continue }
            tasks[device] = Task { [weak self] in await self?.ask(device) }
        }
        known = connected
    }

    private func ask(_ device: HeadphoneDevice) async {
        defer { if !Task.isCancelled { tasks[device] = nil } }
        for delay in Self.attempts {
            await sleep(delay)
            guard !Task.isCancelled else { return }
            let levels = await battery(device)
            guard !Task.isCancelled else { return }
            if let notice = HeadphoneNotice(name: device.name, levels: levels) {
                show(notice)
                announced[device.uid] = now()
                return
            }
        }
    }

    func show(_ notice: HeadphoneNotice) {
        self.notice = notice
        NotchAnnouncement.post(HeadphoneNoticeView.description(of: notice), priority: .medium)
        queue.add(.headphones, for: duration) { [weak self] in self?.notice = nil }
    }
}

// MARK: - CoreAudio

/// Listens to the list of devices. Never opens one.
@MainActor
final class CoreAudioHeadphones: HeadphoneDevices {
    var onChange: (() -> Void)?
    private var listener: AudioObjectPropertyListenerBlock?
    private var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
    )

    func start() {
        guard listener == nil else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.onChange?() }
        }
        self.listener = listener
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
    }

    func stop() {
        guard let listener else { return }
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        self.listener = nil
    }

    func connected() -> Set<HeadphoneDevice> { AudioRouteManager.bluetoothOutputs() }
}
