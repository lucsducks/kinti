//
//  MicrophoneMuteTests.swift
//  boringNotchTests
//
//  Muting against made-up devices. The real microphone is never touched.
//

import XCTest
@testable import boringNotch

@MainActor
final class MicrophoneMuteTests: XCTestCase {
    private final class FakeDevices: InputDevices {
        struct Device { var muted: Bool?; var level: Double? }
        var onChange: (() -> Void)?
        var all: [String: Device] = [:]
        var defaultDevice: String?
        var refusesMute = false

        func start() {}
        func exists(_ device: String) -> Bool { all[device] != nil }
        func isMuted(_ device: String) -> Bool? { all[device]?.muted }
        func level(of device: String) -> Double? { all[device]?.level }
        func setMuted(_ muted: Bool, _ device: String) -> Bool {
            guard all[device]?.muted != nil, !refusesMute else { return false }
            all[device]?.muted = muted
            onChange?()
            return true
        }
        func setLevel(_ level: Double, _ device: String) -> Bool {
            guard all[device]?.level != nil else { return false }
            all[device]?.level = level
            onChange?()
            return true
        }
        func select(_ device: String?) { defaultDevice = device; onChange?() }
    }

    private var devices = FakeDevices()
    private var saved: [String: Double] = [:]

    private func makeMicrophone(start: Bool = true) -> MicrophoneMute {
        let microphone = MicrophoneMute(devices: devices, load: { self.saved }, save: { self.saved = $0 })
        if start { microphone.start() }
        return microphone
    }

    override func setUp() async throws {
        devices.all = ["built-in": .init(muted: false, level: 0.6), "usb": .init(muted: nil, level: 0.4), "fixed": .init()]
        devices.defaultDevice = "built-in"
    }

    func testMuteSwitch() {
        let microphone = makeMicrophone()
        XCTAssertTrue(microphone.isAvailable)
        microphone.toggle()
        XCTAssertTrue(microphone.isMuted)
        XCTAssertEqual(devices.all["built-in"]?.muted, true)
        XCTAssertEqual(devices.all["built-in"]?.level, 0.6, "the level is left alone")
        microphone.toggle()
        XCTAssertFalse(microphone.isMuted)
        XCTAssertTrue(saved.isEmpty)
    }

    func testLevelWhenThereIsNoSwitch() {
        devices.defaultDevice = "usb"
        let microphone = makeMicrophone()
        microphone.toggle()
        XCTAssertTrue(microphone.isMuted)
        XCTAssertEqual(devices.all["usb"]?.level, 0)
        microphone.toggle()
        XCTAssertEqual(devices.all["usb"]?.level, 0.4)
    }

    func testLevelWhenTheSwitchIsRefused() {
        devices.refusesMute = true
        let microphone = makeMicrophone()
        microphone.toggle()
        XCTAssertTrue(microphone.isMuted)
        XCTAssertEqual(devices.all["built-in"]?.level, 0)
        microphone.toggle()
        XCTAssertEqual(devices.all["built-in"]?.level, 0.6)
    }

    func testDeviceThatAllowsNeither() {
        devices.defaultDevice = "fixed"
        let microphone = makeMicrophone()
        XCTAssertFalse(microphone.isAvailable)
        microphone.toggle()
        XCTAssertFalse(microphone.isMuted, "it must never claim to be silent")
        devices.select(nil)
        microphone.toggle()
        XCTAssertFalse(microphone.isMuted || microphone.isAvailable)
    }

    func testMuteFollowsTheDefaultDevice() {
        let microphone = makeMicrophone()
        microphone.toggle()
        devices.select("usb")
        XCTAssertTrue(microphone.isMuted)
        XCTAssertEqual(devices.all["usb"]?.level, 0)
        XCTAssertEqual(devices.all["built-in"]?.muted, false, "the other one is given back")
        microphone.toggle()
        XCTAssertEqual(devices.all["usb"]?.level, 0.4)

        devices.select("built-in")
        XCTAssertFalse(microphone.isMuted, "nothing follows an open microphone")
        microphone.toggle()
        devices.select("fixed")
        XCTAssertFalse(microphone.isMuted, "the new one could not be silenced, and says so")
    }

    func testChangesMadeElsewhereAreShownAndRespected() {
        let microphone = makeMicrophone()
        _ = devices.setMuted(true, "built-in")
        XCTAssertTrue(microphone.isMuted)
        microphone.stop()
        XCTAssertEqual(devices.all["built-in"]?.muted, true, "someone else muted it")

        _ = devices.setMuted(false, "built-in")
        let second = makeMicrophone()
        second.toggle()
        _ = devices.setMuted(false, "built-in")
        XCTAssertFalse(second.isMuted)
        XCTAssertTrue(saved.isEmpty)
    }

    func testQuittingAndCrashingLeaveNobodyMuted() {
        let microphone = makeMicrophone()
        microphone.toggle()
        microphone.stop()
        XCTAssertEqual(devices.all["built-in"]?.muted, false)

        devices.defaultDevice = "usb"
        makeMicrophone().toggle()
        XCTAssertEqual(saved, ["usb": 0.4])
        devices.onChange = nil // the app is gone
        let next = makeMicrophone()
        XCTAssertEqual(devices.all["usb"]?.level, 0.4)
        XCTAssertFalse(next.isMuted)
        XCTAssertTrue(saved.isEmpty)
    }

    func testAnUnpluggedDeviceIsGivenBackWhenItReturns() {
        devices.defaultDevice = "usb"
        let microphone = makeMicrophone()
        microphone.toggle()
        devices.all["usb"] = nil
        devices.select("built-in")
        XCTAssertTrue(microphone.isMuted)
        microphone.toggle()
        devices.all["usb"] = .init(muted: nil, level: 0)
        devices.onChange?()
        XCTAssertEqual(devices.all["usb"]?.level, 0.4)
        XCTAssertFalse(microphone.isMuted)
    }
}
