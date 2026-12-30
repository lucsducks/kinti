//
//  ScreenshotFolderWatcher.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Tells which screenshots appear in a folder. macOS says when the folder
//  changes, so nothing is asked in between; and it marks its screenshots, so
//  their names, which depend on the language, do not matter. Only reads.
//

import Foundation
import UniformTypeIdentifiers

final class ScreenshotFolderWatcher: @unchecked Sendable {
    /// How long a name may take to become a finished, marked file.
    private static let settling: [DispatchTimeInterval] = [.milliseconds(250), .milliseconds(1_000), .seconds(3)]

    private let folder: URL
    private let started: Date
    private let onNew: @Sendable ([URL]) -> Void
    /// Everything below is only used here.
    private let queue = DispatchQueue(label: "com.lucsducks.kinti.screenshots", qos: .utility)
    private var source: DispatchSourceFileSystemObject?
    private var known: Set<String> = []
    private var pending: [String: Int] = [:]
    private var isScanScheduled = false

    /// - Parameter onNew: Called on a background queue, the oldest first.
    init?(folder: URL, now: Date = .now, onNew: @escaping @Sendable ([URL]) -> Void) {
        self.folder = folder
        // A file system may keep whole seconds only.
        started = now.addingTimeInterval(-2)
        self.onNew = onNew
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: queue)
        source.setCancelHandler { close(descriptor) }
        source.setEventHandler { [weak self] in self?.folderChanged() }
        self.source = source
        queue.async { [self] in known = Set(names()) }
        source.resume()
    }

    deinit { source?.cancel() }

    private func names() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.filter { !$0.hasPrefix(".") } ?? []
    }

    private func folderChanged() {
        let current = Set(names())
        for name in current.subtracting(known) { pending[name] = 0 }
        known = current
        pending = pending.filter { current.contains($0.key) }
        scheduleScan(after: Self.settling[0])
    }

    private func scheduleScan(after delay: DispatchTimeInterval) {
        guard !pending.isEmpty, !isScanScheduled else { return }
        isScanScheduled = true
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in self?.scan() }
    }

    private func scan() {
        isScanScheduled = false
        var found: [(url: URL, created: Date)] = []
        var next = Self.settling.count
        for (name, attempt) in pending {
            let url = folder.appendingPathComponent(name)
            if let created = Self.screenshotDate(url) {
                pending[name] = nil
                // An old one that was renamed or moved here is not new.
                if created >= started { found.append((url, created)) }
            } else if attempt + 1 < Self.settling.count {
                pending[name] = attempt + 1
                next = min(next, attempt + 1)
            } else {
                pending[name] = nil
            }
        }
        if next < Self.settling.count { scheduleScan(after: Self.settling[next]) }
        if !found.isEmpty { onNew(found.sorted { $0.created < $1.created }.map(\.url)) }
    }

    /// When it was made; nil unless it is a finished picture macOS marked as a
    /// screenshot. The contents are not opened.
    static func screenshotDate(_ url: URL) -> Date? {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentTypeKey, .creationDateKey, .fileSizeKey]
        guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true, (values.fileSize ?? 0) > 0,
              values.contentType?.conforms(to: .image) == true || values.contentType?.conforms(to: .pdf) == true,
              isMarked(url) else { return nil }
        return values.creationDate
    }

    static let mark = "com.apple.metadata:kMDItemIsScreenCapture"

    private static func isMarked(_ url: URL) -> Bool {
        var buffer = [UInt8](repeating: 0, count: 128)
        let length = getxattr(url.path, mark, &buffer, buffer.count, 0, 0)
        guard length > 0 else { return false }
        let value = try? PropertyListSerialization.propertyList(from: Data(buffer.prefix(length)), format: nil)
        return (value as? NSNumber)?.boolValue == true
    }
}
