//
//  HeadphoneBatteryTests.swift
//  boringNotchTests
//
//  With made-up headphones; Bluetooth and sound are never touched.
//

import XCTest
@testable import boringNotch

@MainActor
final class HeadphoneBatteryTests: XCTestCase {
    private final class Devices: HeadphoneDevices {
        var onChange: (() -> Void)?
        var list: Set<HeadphoneDevice> = []
        var isListening = false
        func start() { isListening = true }
        func stop() { isListening = false }
        func connected() -> Set<HeadphoneDevice> { list }
    }

    private let buds = HeadphoneDevice(uid: "AA-BB-CC-DD-EE-FF:output", name: "AirPods Pro de Ana")
    private var date = Date(timeIntervalSince1970: 1_000)
    private var answers: [[String: Int]] = []
    private var asked = 0
    private var isHiding = false

    private func make(_ devices: Devices) -> HeadphoneBattery {
        HeadphoneBattery(devices: devices, now: { self.date }, sleep: { duration in
            // The notice stays until the test lets it go.
            while duration == HeadphoneBattery.duration, !self.isHiding, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(5)) }
        }, battery: { _ in
            self.asked += 1
            return self.answers.isEmpty ? [:] : self.answers.removeFirst()
        })
    }

    private func settle() async { try? await Task.sleep(for: .milliseconds(250)) }

    func testAnnouncesOnlyWhatConnectsNow() async {
        let devices = Devices()
        devices.list = [buds]
        let battery = make(devices)
        battery.start()
        devices.onChange?()
        await settle()
        XCTAssertEqual(asked, 0)

        devices.list = []
        devices.onChange?()
        devices.list = [buds]
        // The second answer is the first with something in it.
        answers = [[:], ["Left": 80, "Right": 62, "Case": 40]]
        devices.onChange?()
        await settle()
        XCTAssertEqual(asked, 2)
        XCTAssertEqual(battery.notice?.playing, 62)
        XCTAssertEqual(battery.notice?.chargingCase, 40)
        isHiding = true
        await settle()
        XCTAssertNil(battery.notice, "nothing permanent")

        // Back soon after: not again. Later: yes.
        for (minutes, expected) in [(1.0, 2), (10, 3)] {
            devices.list = []
            devices.onChange?()
            date += minutes * 60
            devices.list = [buds]
            answers = [["Main": 50]]
            devices.onChange?()
            await settle()
            XCTAssertEqual(asked, expected)
        }
    }

    func testStaysQuietWithoutAnAnswer() async {
        let devices = Devices(), battery = make(devices)
        // The last attempt waits as long as a notice stays; here nothing has to wait.
        isHiding = true
        battery.start()
        devices.list = [buds]
        devices.onChange?()
        await settle()
        XCTAssertEqual(asked, HeadphoneBattery.attempts.count)
        XCTAssertNil(battery.notice)
        battery.stop()
        XCTAssertFalse(devices.isListening)
        XCTAssertNil(devices.onChange)
    }

    func testReport() {
        func report(_ devices: String) -> Data { Data(#"{"SPBluetoothDataType":[{"device_connected":[\#(devices)]}]}"#.utf8) }
        func levels(_ data: Data, _ name: String = "Buds", _ address: String = "AA-BB-CC-DD-EE-FF") -> [String: Int] {
            HeadphoneReport.levels(data, name: name, address: address).mapValues(\.intValue)
        }
        let full = report(#"{"Buds":{"device_address":"11:11:11:11:11:11","device_batteryLevelMain":"9%"}},{"Other":{"device_address":"AA:BB:CC:DD:EE:FF","device_batteryLevelLeft":"80%","device_batteryLevelRight":"0%","device_batteryLevelCase":"x"}}"#)
        XCTAssertEqual(levels(full), ["Left": 80, "Right": 0], "the address decides, not the name")
        XCTAssertEqual(levels(full, "Buds", ""), ["Main": 9])
        XCTAssertEqual(levels(full, "Nobody", ""), [:])
        XCTAssertEqual(levels(report(#"{"Buds":{"device_minorType":"Loudspeaker","device_batteryLevelMain":"50%"}}"#), "Buds", ""), [:])
        XCTAssertEqual(levels(report(#"{"Buds":{"device_batteryLevelMain":"250%"}}"#)), [:])
        // What another version of macOS may answer.
        for text in ["", "[]", "{}", #"{"SPBluetoothDataType":{}}"#, #"{"SPBluetoothDataType":[{"device_connected":"x"}]}"#, #"{"SPBluetoothDataType":[{"device_title":[{}]}]}"#] {
            XCTAssertEqual(levels(Data(text.utf8)), [:], text)
        }
    }

    func testReadings() {
        XCTAssertNil(HeadphoneNotice(name: "x", levels: [:]))
        XCTAssertNil(HeadphoneNotice(name: "x", levels: ["Main": 300]))
        XCTAssertEqual(HeadphoneNotice(name: "x", levels: ["Main": 0])?.playing, 0)
        XCTAssertEqual(HeadphoneNotice(name: "AirPods Pro", levels: ["Main": 5])?.symbol, "airpodspro")
        XCTAssertEqual(buds.address, "AA-BB-CC-DD-EE-FF")
    }
}
