//
//  ShelfDropService.swift
//  boringNotch
//
//  Created by Alexander on 2025-09-26.
//

import AppKit
import Foundation
import UniformTypeIdentifiers

struct ShelfDropService {
    static func items(from providers: [NSItemProvider]) async -> [ShelfItem] {
        // Process providers concurrently for better performance with large drops
        await withTaskGroup(of: ShelfItem?.self) { group in
            for provider in providers {
                group.addTask {
                    await processProvider(provider)
                }
            }

            var results: [ShelfItem] = []
            results.reserveCapacity(providers.count)

            for await item in group {
                if let item = item {
                    results.append(item)
                }
            }

            return results
        }
    }

    /// Which `NSItemProvider` path produced a file item. Logged so we can
    /// tell which drops make the system copy files into `TemporaryDrop`.
    enum FileSource: String {
        case fileURL = "public.file-url"
        case url = "public.url"
        case item = "public.item"
    }

    private static func processProvider(_ provider: NSItemProvider) async -> ShelfItem? {
        if let actualFileURL = await provider.extractFileURL() {
            return await fileItem(for: actualFileURL, source: .fileURL, provider: provider)
        }

        if let url = await provider.extractURL() {
            if url.isFileURL {
                return await fileItem(for: url, source: .url, provider: provider)
            } else {
                return await ShelfItem(kind: .link(url: url), isTemporary: false)
            }
        }

        if let text = await provider.extractText() {
            return await ShelfItem(kind: .text(string: text), isTemporary: false)
        }

        if let data = await provider.loadData() {
            if let tempDataURL = await TemporaryFileStorageService.shared.createTempFile(for: .data(data, suggestedName: provider.suggestedName)),
               let bookmark = createBookmark(for: tempDataURL) {
                return await ShelfItem(kind: .file(bookmark: bookmark), isTemporary: true)
            }
            return nil
        }

        if let fileURL = await provider.extractItem() {
            return await fileItem(for: fileURL, source: .item, provider: provider)
        }

        return nil
    }

    private static func fileItem(for url: URL, source: FileSource, provider: NSItemProvider) async -> ShelfItem? {
        guard let bookmark = createBookmark(for: url) else { return nil }
        let isTemporary = TemporaryFileStorageService.shared.isTemporaryDropURL(url)
        logDrop(of: url, source: source, isCopy: isTemporary, provider: provider)
        return await ShelfItem(kind: .file(bookmark: bookmark), isTemporary: isTemporary)
    }

    private static func logDrop(of url: URL, source: FileSource, isCopy: Bool, provider: NSItemProvider) {
        let size = (try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0
        let formattedSize = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
        let types = provider.registeredTypeIdentifiers.joined(separator: ",")
        if isCopy {
            Log.shelf.notice("Drop via \(source.rawValue, privacy: .public) is a system copy in TemporaryDrop (\(formattedSize, privacy: .public)); types: \(types, privacy: .public)")
        } else {
            Log.shelf.debug("Drop via \(source.rawValue, privacy: .public) references the original file (\(formattedSize, privacy: .public)); types: \(types, privacy: .public)")
        }
    }

    private static func createBookmark(for url: URL) -> Data? {
        return (try? Bookmark(url: url))?.data
    }
}
