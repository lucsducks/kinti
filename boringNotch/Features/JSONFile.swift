//
//  JSONFile.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import Foundation

/// A small file in the app's own container. Written as a whole or not at all.
struct JSONFile<Value: Codable> {
    let url: URL

    /// `Application Support/Kinti/<name>`, inside the container.
    static func inContainer(_ name: String) -> JSONFile {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return JSONFile(url: support.appendingPathComponent("Kinti", isDirectory: true).appendingPathComponent(name))
    }

    /// nil when there is none yet. A file that cannot be read is moved aside
    /// rather than written over: whatever is in it may still be saved by hand.
    func load() throws -> Value? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        do {
            return try JSONDecoder().decode(Value.self, from: data)
        } catch {
            let stamp = Int(Date.now.timeIntervalSince1970)
            let name = "\(url.deletingPathExtension().lastPathComponent)-unreadable-\(stamp).\(url.pathExtension)"
            try FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appendingPathComponent(name))
            return nil
        }
    }

    func save(_ value: Value) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
