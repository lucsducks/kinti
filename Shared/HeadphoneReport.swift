//
//  HeadphoneReport.swift
//
//  Reads battery levels out of `system_profiler SPBluetoothDataType -json`,
//  the only public place macOS has them. Its keys are not documented, so
//  whatever is missing or odd simply is not reported.
//
//  The parser is by Ramez Amr Ibrahim (TheBoredTeam/boring.notch#1863).
//

import Foundation

enum HeadphoneReport {
    static func levels(_ data: Data, name: String, address: String) -> [String: NSNumber] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let radios = root["SPBluetoothDataType"] as? [[String: Any]] else { return [:] }
        let devices = radios.flatMap { $0["device_connected"] as? [[String: [String: Any]]] ?? [] }.flatMap { $0 }
        func plain(_ address: String?) -> String { (address ?? "").filter(\.isHexDigit).uppercased() }
        let wanted = plain(address)
        let byAddress = wanted.count == 12 ? devices.first { plain($0.value["device_address"] as? String) == wanted } : nil
        guard let info = (byAddress ?? devices.first { $0.key == name })?.value else { return [:] }
        // A loudspeaker is not something one wears.
        if (info["device_minorType"] as? String)?.localizedCaseInsensitiveContains("speaker") == true { return [:] }

        func level(_ key: String) -> Int? {
            guard let value = info["device_batteryLevel" + key],
                  let n = Int(String(describing: value).trimmingCharacters(in: CharacterSet(charactersIn: "% "))),
                  (0...100).contains(n) else { return nil }
            return n
        }
        var levels: [String: NSNumber] = [:]
        for key in ["Left", "Right", "Main", "Case"] {
            if let value = level(key) { levels[key] = NSNumber(value: value) }
        }
        if levels["Main"] == nil, let value = level("") { levels["Main"] = NSNumber(value: value) }
        if levels["Case"] == nil, let value = level("ChargingCase") { levels["Case"] = NSNumber(value: value) }
        return levels
    }
}
