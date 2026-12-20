//
//  TemporaryFileStorageService.swift
//  boringNotch
//
//  Created by Alexander on 2025-09-24.
//

import Foundation
import AppKit
import UniformTypeIdentifiers

enum TempFileType {
    case data(Data, suggestedName: String?)
    case text(String)
    case url(URL)
}

final class TemporaryFileStorageService: Sendable {
    static let shared = TemporaryFileStorageService()

    /// Orphaned `TemporaryDrop` entries younger than this are never purged, so
    /// a drop that is still being written (or another running instance's
    /// not-yet-persisted item) is left alone.
    static let defaultOrphanMinimumAge: TimeInterval = 6 * 60 * 60

    /// `TemporaryDrop` copies of removed shelf items are deleted after this
    /// delay, so a drag destination (Mail, AirDrop, …) that reads the file
    /// lazily can still finish. Leftovers are caught by the startup purge.
    static let defaultDeferredRemovalDelay: TimeInterval = 120

    private let temporaryDropRootOverride: URL?
    private let temporaryDirectoryOverride: URL?
    private let orphanMinimumAge: TimeInterval
    private let deferredRemovalDelay: TimeInterval

    init(
        temporaryDropRoot: URL? = nil,
        temporaryDirectory: URL? = nil,
        orphanMinimumAge: TimeInterval = TemporaryFileStorageService.defaultOrphanMinimumAge,
        deferredRemovalDelay: TimeInterval = TemporaryFileStorageService.defaultDeferredRemovalDelay
    ) {
        self.temporaryDropRootOverride = temporaryDropRoot
        self.temporaryDirectoryOverride = temporaryDirectory
        self.orphanMinimumAge = orphanMinimumAge
        self.deferredRemovalDelay = deferredRemovalDelay
    }

    // MARK: - Public Interface

    /// Creates a temporary file and tracks it for manual cleanup
    func createTempFile(for type: TempFileType) async -> URL? {
        return await withCheckedContinuation { continuation in
            let result = createTempFile(for: type)
            continuation.resume(returning: result)
        }
    }

    /// Deletes `url` immediately, but only when it lives inside a directory
    /// this service manages (`NSTemporaryDirectory()` or `Caches/TemporaryDrop`).
    /// Empty parent folders are removed up to, never including, that root.
    func removeTemporaryFileIfNeeded(at url: URL) {
        guard let rootDirectory = managedTemporaryRoot(for: url) else {
            Log.shelf.debug("Attempted to remove temporary file outside temp directory: \(url.path)")
            return
        }

        let rootDepth = canonicalComponents(of: rootDirectory).count
        do {
            try FileManager.default.removeItem(at: url)
            Log.shelf.debug("Deleted file: \(url.path)")

            var folderURL = canonicalURL(of: url).deletingLastPathComponent()
            while canonicalComponents(of: folderURL).count > rootDepth {
                let contents = try FileManager.default.contentsOfDirectory(atPath: folderURL.path)
                guard contents.isEmpty else {
                    Log.shelf.debug("Folder not deleted — it still contains \(contents.count) item(s).")
                    break
                }
                try FileManager.default.removeItem(at: folderURL)
                Log.shelf.debug("Folder was empty, deleted folder: \(folderURL.path)")
                folderURL.deleteLastPathComponent()
            }
        } catch {
            Log.shelf.error("Error: \(error.localizedDescription)")
        }
    }

    /// Schedules deletion of a `TemporaryDrop` copy after `deferredRemovalDelay`.
    /// `isStillReferenced` is asked right before deleting; if it returns true
    /// (the file was added back to the shelf meanwhile) nothing is removed.
    func scheduleTemporaryDropRemoval(
        at url: URL,
        isStillReferenced: @escaping @Sendable (URL) async -> Bool = { _ in false }
    ) {
        guard isTemporaryDropURL(url) else { return }
        let delay = deferredRemovalDelay
        Task.detached(priority: .utility) { [self] in
            if delay > 0 {
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            guard await !isStillReferenced(url) else {
                Log.shelf.debug("Skipped deferred removal; file is referenced again: \(url.path)")
                return
            }
            self.removeTemporaryFileIfNeeded(at: url)
        }
    }

    func isTemporaryDropURL(_ url: URL) -> Bool {
        guard let rootDirectory = temporaryDropDirectoryURL else { return false }
        return isDescendant(url, of: rootDirectory)
    }

    /// Removes top-level `TemporaryDrop` entries that no shelf item references.
    ///
    /// Fails closed: an entry is kept when its name appears anywhere in a
    /// referenced path (even if the paths differ by symlinks, `/private`, or
    /// case), when its age cannot be read, or when it is younger than
    /// `orphanMinimumAge`. Callers must only pass a complete reference list.
    /// - Returns: the number of entries removed.
    @discardableResult
    func cleanupOrphanedTemporaryDropFiles(referencedURLs: [URL], now: Date = Date()) -> Int {
        guard let rootDirectory = temporaryDropDirectoryURL else { return 0 }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: rootDirectory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return 0
        }

        var protectedNames = Set<String>()
        for url in referencedURLs {
            for component in url.standardizedFileURL.pathComponents + canonicalComponents(of: url) {
                protectedNames.insert(component.lowercased())
            }
        }

        let entries: [URL]
        do {
            entries = try FileManager.default.contentsOfDirectory(
                at: rootDirectory,
                includingPropertiesForKeys: [.contentModificationDateKey, .creationDateKey],
                options: []
            )
        } catch {
            Log.shelf.error("Failed to list temporary drop files: \(error.localizedDescription)")
            return 0
        }

        var removedCount = 0
        var removedBytes: Int64 = 0
        for entry in entries {
            guard !protectedNames.contains(entry.lastPathComponent.lowercased()) else { continue }

            let values = try? entry.resourceValues(forKeys: [.contentModificationDateKey, .creationDateKey])
            guard let lastTouched = [values?.contentModificationDate, values?.creationDate].compactMap({ $0 }).max(),
                  now.timeIntervalSince(lastTouched) >= orphanMinimumAge else {
                continue
            }

            let size = allocatedSize(of: entry)
            do {
                try FileManager.default.removeItem(at: entry)
                removedCount += 1
                removedBytes += size
            } catch {
                Log.shelf.error("Failed to remove orphaned temporary drop at \(entry.path): \(error.localizedDescription)")
            }
        }

        if removedCount > 0 {
            let formatted = ByteCountFormatter.string(fromByteCount: removedBytes, countStyle: .file)
            Log.shelf.notice("Purged \(removedCount) orphaned temporary drop(s), freeing \(formatted, privacy: .public)")
        }
        return removedCount
    }

    // MARK: - Private Implementation

    private func createTempFile(for type: TempFileType) -> URL? {
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
        let uuid = UUID().uuidString

        switch type {
        case .data(let data, let suggestedName):
            let filename = suggestedName ?? ".dat"
            let dirURL = tempDir.appendingPathComponent(uuid, isDirectory: true)
            let fileURL = dirURL.appendingPathComponent(filename)

            do {
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                try data.write(to: fileURL)
                return fileURL
            } catch {
                Log.shelf.error("Error: \(error)")
                return nil
            }

        case .text(let string):
            let filename = "\(uuid).txt"
            let dirURL = tempDir.appendingPathComponent(uuid, isDirectory: true)
            let fileURL = dirURL.appendingPathComponent(filename)

            guard let data = string.data(using: .utf8) else {
                Log.shelf.error("❌ Failed to convert text to data")
                return nil
            }

            do {
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                try data.write(to: fileURL)
                return fileURL
            } catch {
                Log.shelf.error("Error: \(error)")
                return nil
            }

        case .url(let url):
            let filename = "\(url.host ?? uuid).webloc"
            let dirURL = tempDir.appendingPathComponent(uuid, isDirectory: true)
            let fileURL = dirURL.appendingPathComponent(filename)

            let weblocContent = createWeblocContent(for: url)
            guard let data = weblocContent.data(using: String.Encoding.utf8) else {
                Log.shelf.error("❌ Failed to create webloc data")
                return nil
            }

            do {
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                try data.write(to: fileURL)
                return fileURL
            } catch {
                Log.shelf.error("Error: \(error)")
                return nil
            }
        }
    }

    private var temporaryDropDirectoryURL: URL? {
        if let temporaryDropRootOverride { return temporaryDropRootOverride }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("TemporaryDrop", isDirectory: true)
    }

    private var managedTemporaryDirectoryURL: URL {
        temporaryDirectoryOverride ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
    }

    private func managedTemporaryRoot(for url: URL) -> URL? {
        // Most specific root first, so folder cleanup never climbs past it.
        if let temporaryDropDirectoryURL, isDescendant(url, of: temporaryDropDirectoryURL) {
            return temporaryDropDirectoryURL
        }
        let tempDirectory = managedTemporaryDirectoryURL
        if isDescendant(url, of: tempDirectory) {
            return tempDirectory
        }
        return nil
    }

    /// Absolute path with `..`/`.` removed and symlinks resolved, so that
    /// `/var/...` and `/private/var/...` compare equal.
    private func canonicalURL(of url: URL) -> URL {
        url.standardizedFileURL.resolvingSymlinksInPath().standardizedFileURL
    }

    private func canonicalComponents(of url: URL) -> [String] {
        canonicalURL(of: url).pathComponents
    }

    /// Strict (case-sensitive) containment check on canonical paths. Used to
    /// gate deletions, so any mismatch means "outside" and nothing is removed.
    private func isDescendant(_ url: URL, of rootDirectory: URL) -> Bool {
        let pathComponents = canonicalComponents(of: url)
        let rootComponents = canonicalComponents(of: rootDirectory)
        return pathComponents.count > rootComponents.count
            && pathComponents.starts(with: rootComponents)
    }

    private func allocatedSize(of url: URL) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        if let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true {
            return Int64(values.totalFileAllocatedSize ?? 0)
        }
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            total += Int64((try? fileURL.resourceValues(forKeys: Set(keys)).totalFileAllocatedSize) ?? 0)
        }
        return total
    }

    private func createFile(at url: URL, data: Data) -> URL? {
        do {
            try data.write(to: url)
            return url
        } catch {
            Log.shelf.error("❌ Failed to create temp file at \(url.path): \(error)")
            return nil
        }
    }
    func createZip(from urls: [URL], suggestedName: String? = nil) async -> URL? {
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
        let uuid = UUID().uuidString
        let workingDir = tempDir.appendingPathComponent("zip_\(uuid)", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: workingDir, withIntermediateDirectories: true)
        } catch {
            Log.shelf.error("❌ Failed to create zip working directory: \(error)")
            return nil
        }

        // Helper to run zip process
        func runZip(arguments: [String], currentDirectory: URL) -> Bool {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            proc.arguments = arguments
            proc.currentDirectoryURL = currentDirectory
            do {
                try proc.run()
                proc.waitUntilExit()
                return proc.terminationStatus == 0
            } catch {
                Log.shelf.error("❌ Failed to run zip: \(error)")
                return false
            }
        }

        // Single-item optimization: do not copy contents into the working dir.
        if urls.count == 1, let src = urls.first {
            let isDir = (try? src.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let baseName = src.lastPathComponent
            let archiveName: String
            if isDir {
                // Folder: name as FolderName.zip and include the folder itself in the archive
                archiveName = "\(baseName).zip"
                let archiveURL = workingDir.appendingPathComponent(archiveName)
                // Run zip from the parent directory so the folder is stored as top-level entry
                let parent = src.deletingLastPathComponent()
                let args = ["-r", "-q", archiveURL.path, baseName]
                let ok = runZip(arguments: args, currentDirectory: parent)
                if ok {
                    return archiveURL
                } else {
                    return nil
                }
            } else {
                // File: include the file only (no parent folders). Name should include original extension.
                archiveName = "\(baseName).zip"
                let archiveURL = workingDir.appendingPathComponent(archiveName)
                let parent = src.deletingLastPathComponent()
                // -j to junk paths and store only the file
                let args = ["-j", "-q", archiveURL.path, baseName]
                let ok = runZip(arguments: args, currentDirectory: parent)
                if ok {
                    return archiveURL
                } else {
                    return nil
                }
            }
        }

        // Multi-item: copy items into working dir (so their relative structure is preserved), zip, then remove copies.
        for src in urls {
            let dest = workingDir.appendingPathComponent(src.lastPathComponent)
            do {
                if FileManager.default.fileExists(atPath: dest.path) {
                    // Avoid collision by appending a suffix
                    let unique = "\(UUID().uuidString)_\(src.lastPathComponent)"
                    try FileManager.default.copyItem(at: src, to: workingDir.appendingPathComponent(unique))
                } else {
                    try FileManager.default.copyItem(at: src, to: dest)
                }
            } catch {
                Log.shelf.error("⚠️ Failed to copy \(src.path) to working dir: \(error)")
            }
        }

        let archiveName = suggestedName ?? "Archive.zip"
        let archiveURL = workingDir.appendingPathComponent(archiveName)
        let args = ["-r", "-q", archiveURL.path, "."]
        let ok = runZip(arguments: args, currentDirectory: workingDir)
        if ok {
            // Remove the copied (uncompressed) items so the temp folder contains only the archive
            do {
                let contents = try FileManager.default.contentsOfDirectory(at: workingDir, includingPropertiesForKeys: nil)
                for file in contents {
                    if file.standardizedFileURL != archiveURL.standardizedFileURL {
                        try FileManager.default.removeItem(at: file)
                    }
                }
            } catch {
                Log.shelf.error("⚠️ Failed to cleanup working directory after zip: \(error)")
            }
            return archiveURL
        } else {
            return nil
        }
    }

    // MARK: - Content Creation Helpers

    private func createWeblocContent(for url: URL) -> String {
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>URL</key>
            <string>\(url.absoluteString)</string>
        </dict>
        </plist>
        """
    }
}
