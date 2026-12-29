//
//  ShelfStateViewModel.swift
//  boringNotch
//
//  Created by Alexander on 2025-10-09.

import Foundation
import AppKit

@MainActor
final class ShelfStateViewModel: ObservableObject {
    static let shared = ShelfStateViewModel()

    @Published private(set) var items: [ShelfItem] = [] {
        didSet { if persistsChanges { schedulePersistence() } }
    }

    @Published var isLoading: Bool = false

    var isEmpty: Bool { items.isEmpty }

    // Debounced persistence
    private var persistenceTask: Task<Void, Never>?
    private let persistenceDelay: Duration = .seconds(1)
    private let persistsChanges: Bool

    /// In-memory shelf for tests: never reads or writes the saved shelf.
    init(unsavedItems: [ShelfItem]) {
        persistsChanges = false
        items = unsavedItems
    }

    private init() {
        persistsChanges = true
        let loadResult = ShelfPersistenceService.shared.load()
        items = loadResult.items

        // Only purge orphaned drop copies when every persisted item was read
        // and every file bookmark resolved; otherwise we cannot tell which
        // copies are still referenced.
        guard loadResult.isComplete else {
            Log.shelf.notice("Skipping TemporaryDrop purge: shelf persistence incomplete")
            return
        }

        guard let referencedURLs = referencedFileURLs() else { return }

        Task.detached(priority: .utility) {
            let storage = TemporaryFileStorageService.shared
            storage.cleanupOrphanedTemporaryDropFiles(referencedURLs: referencedURLs)
            storage.cleanupOrphanedTemporaryDirectoryFiles(referencedURLs: referencedURLs)
        }
    }

    /// File URLs of every current shelf item, or nil when some bookmark does
    /// not resolve (then no purge may run, because a copy could be in use).
    private func referencedFileURLs() -> [URL]? {
        var referencedURLs: [URL] = []
        for item in items {
            guard case .file(let bookmarkData) = item.kind else { continue }
            guard let url = Bookmark(data: bookmarkData).resolvedURL else {
                Log.shelf.notice("Skipping TemporaryDrop purge: a shelf bookmark did not resolve")
                return nil
            }
            referencedURLs.append(url)
        }
        return referencedURLs
    }

    /// User-triggered purge from Settings. Copies referenced by shelf items
    /// are kept; returns nil when the purge was skipped for safety.
    func purgeUnusedTemporaryDropCopies() async -> Int? {
        guard let referencedURLs = referencedFileURLs() else { return nil }
        return await Task.detached(priority: .userInitiated) {
            let storage = TemporaryFileStorageService.shared
            let age = TemporaryFileStorageService.manualPurgeMinimumAge
            return storage.cleanupOrphanedTemporaryDropFiles(referencedURLs: referencedURLs, minimumAge: age)
                + storage.cleanupOrphanedTemporaryDirectoryFiles(referencedURLs: referencedURLs, minimumAge: age)
        }.value
    }

    /// True when some current shelf item resolves to `fileURL`.
    func references(fileURL: URL) -> Bool {
        let target = fileURL.standardizedFileURL.resolvingSymlinksInPath().path
        return items.contains { item in
            guard case .file(let bookmarkData) = item.kind,
                  let url = Bookmark(data: bookmarkData).resolvedURL else { return false }
            return url.standardizedFileURL.resolvingSymlinksInPath().path == target
        }
    }

    private func schedulePersistence() {
        persistenceTask?.cancel()
        persistenceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: self?.persistenceDelay ?? .seconds(1))
            guard let self = self, !Task.isCancelled else { return }
            await ShelfPersistenceService.shared.saveAsync(self.items)
        }
    }

    func add(_ newItems: [ShelfItem]) {
        guard !newItems.isEmpty else { return }
        var merged = items
        // Deduplicate by identityKey while preserving order (existing first)
        var seen: Set<String> = Set(merged.map { $0.identityKey })
        for it in newItems {
            let key = it.identityKey
            if !seen.contains(key) {
                merged.append(it)
                seen.insert(key)
            }
        }
        items = merged
    }

    func remove(_ item: ShelfItem) {
        item.cleanupStoredData()
        items.removeAll { $0.id == item.id }
    }

    /// Empties the shelf. Only copies made by the app are deleted; drop copies
    /// wait for the usual grace period, and the user's originals are kept.
    func removeAll(storage: TemporaryFileStorageService = .shared) {
        guard !items.isEmpty else { return }
        let removed = items
        items = []
        ShelfSelectionModel.shared.clear()
        for item in removed {
            item.cleanupStoredData(storage: storage)
        }
        Task { await ThumbnailService.shared.clearCache() }
    }

    func updateBookmark(for item: ShelfItem, bookmark: Data) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        if case .file = items[idx].kind {
            items[idx] = ShelfItem(id: items[idx].id, kind: .file(bookmark: bookmark), isTemporary: items[idx].isTemporary)
        }
    }

    func load(_ providers: [NSItemProvider]) {
        guard !providers.isEmpty else { return }
        isLoading = true
        Task { [weak self] in
            let dropped = await ShelfDropService.items(from: providers)
            await MainActor.run {
                self?.add(dropped)
                self?.isLoading = false
            }
        }
    }

    func cleanupInvalidItems() {
        Task { [weak self] in
            guard let self else { return }
            var invalidIDs: Set<ShelfItem.ID> = []
            for item in self.items {
                switch item.kind {
                case .file(let data):
                    let bookmark = Bookmark(data: data)
                    if await !bookmark.validate() {
                        invalidIDs.insert(item.id)
                        item.cleanupStoredData()
                    }
                default:
                    break
                }
            }
            // The shelf may have been emptied or received new items while the
            // bookmarks were checked, so drop the invalid ones by identity
            // instead of restoring the list read at the start.
            guard !invalidIDs.isEmpty else { return }
            self.items.removeAll { invalidIDs.contains($0.id) }
        }
    }

    /// Resolves the file URL for an item and updates the bookmark if stale.
    /// Use this for user-initiated actions where bookmark refresh is desired.
    func resolveAndUpdateBookmark(for item: ShelfItem) -> URL? {
        guard case .file(let bookmarkData) = item.kind else { return nil }
        let bookmark = Bookmark(data: bookmarkData)
        let result = bookmark.resolve()
        if let refreshed = result.refreshedData, refreshed != bookmarkData {
            NSLog("Bookmark for \(item) stale; refreshing")
            updateBookmark(for: item, bookmark: refreshed)
        }
        return result.url
    }

    func resolveFileURLs(for items: [ShelfItem]) -> [URL] {
        items.compactMap { $0.fileURL }
    }

    @MainActor
    func flushSync() {
        // Cancel any scheduled persistence task (we'll save synchronously now)
        persistenceTask?.cancel()
        persistenceTask = nil

        // Perform a synchronous, atomic save to disk
        ShelfPersistenceService.shared.save(self.items)
    }
}
