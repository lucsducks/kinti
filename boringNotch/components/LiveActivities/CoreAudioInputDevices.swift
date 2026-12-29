//
//  CoreAudioInputDevices.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import AudioToolbox
import CoreAudio
import Foundation

/// Reads and changes properties of input devices. Listens for changes instead
/// of asking for them, and never opens a device.
@MainActor
final class CoreAudioInputDevices: InputDevices {
    var onChange: (() -> Void)?

    private var watched: AudioObjectID?
    private var listener: AudioObjectPropertyListenerBlock?
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    func start() {
        guard listener == nil else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.watchDefault()
                self?.onChange?()
            }
        }
        self.listener = listener
        for selector in [kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDevices] {
            var address = Self.address(selector, kAudioObjectPropertyScopeGlobal)
            AudioObjectAddPropertyListenerBlock(Self.system, &address, .main, listener)
        }
        watchDefault()
    }

    private func watchDefault() {
        let device = defaultID
        guard let listener, device != watched else { return }
        for selector in [kAudioDevicePropertyMute, kAudioHardwareServiceDeviceProperty_VirtualMainVolume] {
            var address = Self.address(selector)
            if let watched { AudioObjectRemovePropertyListenerBlock(watched, &address, .main, listener) }
            if let device, AudioObjectHasProperty(device, &address) {
                AudioObjectAddPropertyListenerBlock(device, &address, .main, listener)
            }
        }
        watched = device
    }

    // MARK: - Devices

    private var defaultID: AudioObjectID? {
        let id: AudioObjectID? = Self.read(
            Self.system, Self.address(kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal), initial: 0
        )
        return id == kAudioObjectUnknown ? nil : id
    }

    var defaultDevice: String? { defaultID.flatMap(Self.uid) }

    func exists(_ device: String) -> Bool { id(for: device) != nil }

    func isMuted(_ device: String) -> Bool? {
        let address = Self.address(kAudioDevicePropertyMute)
        guard let id = id(for: device), Self.isSettable(id, address) else { return nil }
        let value: UInt32? = Self.read(id, address, initial: 0)
        return value.map { $0 != 0 }
    }

    func setMuted(_ muted: Bool, _ device: String) -> Bool {
        guard let id = id(for: device) else { return false }
        return Self.write(id, Self.address(kAudioDevicePropertyMute), UInt32(muted ? 1 : 0))
    }

    func level(of device: String) -> Double? {
        let address = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        guard let id = id(for: device), Self.isSettable(id, address) else { return nil }
        let value: Float32? = Self.read(id, address, initial: 0)
        return value.map(Double.init)
    }

    func setLevel(_ level: Double, _ device: String) -> Bool {
        guard let id = id(for: device) else { return false }
        return Self.write(id, Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume), Float32(level))
    }

    // MARK: - Properties

    private func id(for uid: String) -> AudioObjectID? {
        var address = Self.address(kAudioHardwarePropertyTranslateUIDToDevice, kAudioObjectPropertyScopeGlobal)
        var name = uid as CFString
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = withUnsafeMutablePointer(to: &name) {
            AudioObjectGetPropertyData(Self.system, &address, UInt32(MemoryLayout<CFString>.size), $0, &size, &id)
        }
        return status == noErr && id != kAudioObjectUnknown ? id : nil
    }

    private static func uid(_ id: AudioObjectID) -> String? {
        var address = address(kAudioDevicePropertyDeviceUID, kAudioObjectPropertyScopeGlobal)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    private static func address(
        _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeInput
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func isSettable(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        var settable = DarwinBoolean(false)
        return AudioObjectHasProperty(id, &address)
            && AudioObjectIsPropertySettable(id, &address, &settable) == noErr && settable.boolValue
    }

    private static func read<Value: BitwiseCopyable>(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress, initial: Value) -> Value? {
        var address = address
        var value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        return AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func write<Value: BitwiseCopyable>(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress, _ value: Value) -> Bool {
        var address = address
        var value = value
        return AudioObjectSetPropertyData(id, &address, 0, nil, UInt32(MemoryLayout<Value>.size), &value) == noErr
    }
}
