//
//  ScreenshotShelf.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  New screenshots show up on the shelf. The shelf only points at them: the
//  files stay where macOS saved them, also when they leave the shelf. The app
//  is sandboxed, so the person hands over the folder once.
//

import AppKit
import Combine
import Defaults

extension Defaults.Keys {
    static let screenshotsOnShelf = Key<Bool>("screenshotsOnShelf", default: false)
    static let screenshotFolderBookmark = Key<Data?>("screenshotFolderBookmark", default: nil)
    /// Shelf items put there by this feature, the oldest first.
    static let screenshotShelfItems = Key<[String]>("screenshotShelfItems", default: [])
}

@MainActor
final class ScreenshotShelf: ObservableObject {
    enum Status: Equatable {
        case off
        case needsFolder
        /// The one handed over cannot be read any more.
        case folderUnavailable
        case watching(URL)
        /// macOS saves screenshots somewhere else now.
        case savedElsewhere(current: URL, watched: URL)
    }

    static let shared = ScreenshotShelf(shelf: .shared) { await XPCHelperClient.shared.screenshotFolder() }

    /// More would push out what was put there on purpose.
    static let maximumItems = 6

    @Published private(set) var status = Status.off

    private let shelf: ShelfStateViewModel
    private let systemFolder: () async -> String?
    private var watcher: ScreenshotFolderWatcher?
    private var accessed: URL?
    private var cancellables = Set<AnyCancellable>()

    init(shelf: ShelfStateViewModel, systemFolder: @escaping () async -> String?) {
        self.shelf = shelf
        self.systemFolder = systemFolder
    }

    func followSettings() {
        guard cancellables.isEmpty else { return }
        Defaults.publisher(keys: .screenshotsOnShelf, .screenshotFolderBookmark, .boringShelf, options: [.initial])
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.restart() } }
            .store(in: &cancellables)
        // The place may have been changed meanwhile, or a disk be back.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.restart() } }
            .store(in: &cancellables)
    }

    func stop() {
        watcher = nil
        accessed?.stopAccessingSecurityScopedResource()
        accessed = nil
    }

    func restart() {
        stop()
        guard Defaults[.screenshotsOnShelf], Defaults[.boringShelf] else {
            status = .off
            return
        }
        guard let bookmark = Defaults[.screenshotFolderBookmark] else {
            status = .needsFolder
            return
        }
        var isStale = false
        guard let folder = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, bookmarkDataIsStale: &isStale),
              folder.startAccessingSecurityScopedResource() else {
            status = .folderUnavailable
            return
        }
        accessed = folder
        watch(folder)
        if isStale, let fresh = try? folder.bookmarkData(options: .withSecurityScope) {
            Defaults[.screenshotFolderBookmark] = fresh
        }
    }

    /// Internal for tests, which hand over a folder of their own.
    func watch(_ folder: URL) {
        watcher = ScreenshotFolderWatcher(folder: folder) { [weak self] urls in
            Task { @MainActor in self?.add(urls) }
        }
        status = watcher == nil ? .folderUnavailable : .watching(folder)
        if watcher != nil { Task { await compareWithSystem(folder) } }
    }

    private func compareWithSystem(_ folder: URL) async {
        guard let path = await systemFolder(), status == .watching(folder) else { return }
        let current = URL(fileURLWithPath: path, isDirectory: true)
        if current.resolvingSymlinksInPath().path != folder.resolvingSymlinksInPath().path {
            status = .savedElsewhere(current: current, watched: folder)
        }
    }

    private func add(_ urls: [URL]) {
        let items = urls.compactMap { url in
            (try? Bookmark(url: url)).map { ShelfItem(kind: .file(bookmark: $0.data)) }
        }
        guard !items.isEmpty else { return }
        shelf.add(items)
        // Only its own leave to make room, and only from the shelf.
        let present = Set(shelf.items.map(\.id.uuidString))
        var own = (Defaults[.screenshotShelfItems] + items.map(\.id.uuidString)).filter(present.contains)
        let surplus = Set(own.prefix(max(0, own.count - Self.maximumItems)))
        for item in shelf.items where surplus.contains(item.id.uuidString) { shelf.remove(item) }
        own.removeAll(where: surplus.contains)
        Defaults[.screenshotShelfItems] = own
    }

    // MARK: - Folder

    /// Asks for the folder macOS saves screenshots in, already selected.
    /// - Returns: Whether there is a folder now.
    @discardableResult
    func chooseFolder() async -> Bool {
        let path = await systemFolder()
        let panel = NSOpenPanel()
        panel.message = String(localized: "This is where macOS saves your screenshots. Confirm it so that Kinti can see the new ones.")
        panel.prompt = String(localized: "Use Folder")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = path.map { URL(fileURLWithPath: $0, isDirectory: true) }
        NSApp.activate()
        guard panel.runModal() == .OK, let folder = panel.url else { return false }
        do {
            Defaults[.screenshotFolderBookmark] = try folder.bookmarkData(options: .withSecurityScope)
            return true
        } catch {
            Log.shelf.error("Could not keep the screenshots folder: \((error as NSError).code, privacy: .public)")
            return false
        }
    }

    /// Turning it on asks for the folder if there is none yet; without one it
    /// stays off.
    func setEnabled(_ isEnabled: Bool) {
        guard isEnabled, Defaults[.screenshotFolderBookmark] == nil else {
            Defaults[.screenshotsOnShelf] = isEnabled
            return
        }
        Task { if await chooseFolder() { Defaults[.screenshotsOnShelf] = true } }
    }
}
