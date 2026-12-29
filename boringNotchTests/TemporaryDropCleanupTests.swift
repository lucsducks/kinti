//
//  TemporaryDropCleanupTests.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  Covers TemporaryDrop cleanup (#1744): deletions stay inside the managed
//  roots, the startup purge fails closed (referenced, young, or ambiguous
//  entries are kept), and deferred removal honours re-references.
//

import XCTest
@testable import boringNotch

final class TemporaryDropCleanupTests: XCTestCase {

    private var fixtureRoot: URL!
    private var dropRoot: URL!
    private var tempRoot: URL!
    private var outsideRoot: URL!

    private let fileManager = FileManager.default
    private let oldDate = Date(timeIntervalSinceNow: -2 * 24 * 60 * 60)

    override func setUpWithError() throws {
        try super.setUpWithError()
        fixtureRoot = fileManager.temporaryDirectory
            .appendingPathComponent("TemporaryDropCleanupTests-\(UUID().uuidString)", isDirectory: true)
        dropRoot = fixtureRoot.appendingPathComponent("Caches/TemporaryDrop", isDirectory: true)
        tempRoot = fixtureRoot.appendingPathComponent("tmp", isDirectory: true)
        outsideRoot = fixtureRoot.appendingPathComponent("Documents", isDirectory: true)
        for dir in [dropRoot!, tempRoot!, outsideRoot!] {
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    override func tearDownWithError() throws {
        try? fileManager.removeItem(at: fixtureRoot)
        fixtureRoot = nil
        try super.tearDownWithError()
    }

    // MARK: - Helpers

    private func makeService(minimumAge: TimeInterval = 60 * 60, delay: TimeInterval = 0) -> TemporaryFileStorageService {
        TemporaryFileStorageService(
            temporaryDropRoot: dropRoot,
            temporaryDirectory: tempRoot,
            orphanMinimumAge: minimumAge,
            deferredRemovalDelay: delay
        )
    }

    /// Creates `<root>/<entry>/<name>` and returns the file URL.
    @discardableResult
    private func makeDrop(entry: String = UUID().uuidString, name: String = "file.bin",
                          in root: URL? = nil, aged: Bool = true) throws -> URL {
        let entryURL = (root ?? dropRoot).appendingPathComponent(entry, isDirectory: true)
        try fileManager.createDirectory(at: entryURL, withIntermediateDirectories: true)
        let fileURL = entryURL.appendingPathComponent(name)
        try Data("payload".utf8).write(to: fileURL)
        if aged {
            for url in [fileURL, entryURL] {
                try fileManager.setAttributes([.modificationDate: oldDate, .creationDate: oldDate], ofItemAtPath: url.path)
            }
        }
        return fileURL
    }

    private func exists(_ url: URL) -> Bool {
        fileManager.fileExists(atPath: url.path)
    }

    // MARK: - Emptying the shelf

    @MainActor
    func testEmptyingTheShelfDeletesOnlyTheAppsOwnCopies() async throws {
        // A long delay keeps the deferred removal from running in this test.
        let service = makeService(delay: 3_600)
        let original = try makeDrop(in: outsideRoot)
        let mislabelledOriginal = try makeDrop(in: outsideRoot)
        let appCopy = try makeDrop(in: tempRoot)
        let dropCopy = try makeDrop()

        let shelf = ShelfStateViewModel(unsavedItems: [
            ShelfItem(kind: .file(bookmark: try Bookmark(url: original).data)),
            ShelfItem(kind: .file(bookmark: try Bookmark(url: mislabelledOriginal).data), isTemporary: true),
            ShelfItem(kind: .file(bookmark: try Bookmark(url: appCopy).data), isTemporary: true),
            ShelfItem(kind: .file(bookmark: try Bookmark(url: dropCopy).data), isTemporary: true),
            ShelfItem(kind: .text(string: "note")),
        ])
        shelf.removeAll(storage: service)

        XCTAssertTrue(shelf.isEmpty)
        XCTAssertTrue(exists(original), "the user's file must survive")
        XCTAssertTrue(exists(mislabelledOriginal), "nothing outside the managed folders may be deleted")
        XCTAssertFalse(exists(appCopy))
        XCTAssertTrue(exists(dropCopy), "drop copies wait for the grace period")
    }

    // MARK: - Containment

    func testTemporaryDropURLDetection() throws {
        let service = makeService()
        let inside = try makeDrop()
        XCTAssertTrue(service.isTemporaryDropURL(inside))
        XCTAssertFalse(service.isTemporaryDropURL(dropRoot), "the root itself is not a drop")

        let sibling = fixtureRoot.appendingPathComponent("Caches/TemporaryDrop2/x/file.bin")
        XCTAssertFalse(service.isTemporaryDropURL(sibling), "prefix-only match must not count")

        let escaping = dropRoot.appendingPathComponent("../../Documents/file.bin")
        XCTAssertFalse(service.isTemporaryDropURL(escaping), "`..` escapes must not count")
    }

    func testTemporaryDropURLDetectionThroughSymlinkedRoot() throws {
        let alias = fixtureRoot.appendingPathComponent("DropAlias", isDirectory: true)
        try fileManager.createSymbolicLink(at: alias, withDestinationURL: dropRoot)
        let file = try makeDrop(entry: "E1")
        let viaAlias = alias.appendingPathComponent("E1/file.bin")

        XCTAssertTrue(makeService().isTemporaryDropURL(viaAlias))
        XCTAssertTrue(exists(file))
    }

    // MARK: - Immediate removal

    func testRemoveDeletesFileAndEmptyFolderButNotRoot() throws {
        let service = makeService()
        let file = try makeDrop(entry: "E1")

        service.removeTemporaryFileIfNeeded(at: file)

        XCTAssertFalse(exists(file))
        XCTAssertFalse(exists(dropRoot.appendingPathComponent("E1")))
        XCTAssertTrue(exists(dropRoot), "the managed root must survive")
    }

    func testRemoveKeepsNonEmptyFolder() throws {
        let service = makeService()
        let file = try makeDrop(entry: "E1", name: "a.bin")
        let sibling = try makeDrop(entry: "E1", name: "b.bin")

        service.removeTemporaryFileIfNeeded(at: file)

        XCTAssertFalse(exists(file))
        XCTAssertTrue(exists(sibling))
    }

    func testRemoveNeverTouchesFilesOutsideManagedRoots() throws {
        let service = makeService()
        let outside = try makeDrop(entry: "E1", in: outsideRoot)
        let escaping = dropRoot.appendingPathComponent("../../Documents/E1/file.bin")

        service.removeTemporaryFileIfNeeded(at: outside)
        service.removeTemporaryFileIfNeeded(at: escaping)

        XCTAssertTrue(exists(outside))
    }

    func testRemoveTemporaryDirectoryFileStillWorks() throws {
        let service = makeService()
        let file = try makeDrop(entry: "T1", in: tempRoot)

        service.removeTemporaryFileIfNeeded(at: file)

        XCTAssertFalse(exists(file))
        XCTAssertTrue(exists(tempRoot))
    }

    // MARK: - Startup purge

    func testPurgeRemovesOnlyOldUnreferencedEntries() throws {
        let service = makeService()
        let referenced = try makeDrop(entry: "KEEP")
        let orphan = try makeDrop(entry: "ORPHAN")
        let young = try makeDrop(entry: "YOUNG", aged: false)

        let removed = service.cleanupOrphanedTemporaryDropFiles(referencedURLs: [referenced])

        XCTAssertEqual(removed, 1)
        XCTAssertTrue(exists(referenced))
        XCTAssertFalse(exists(orphan.deletingLastPathComponent()))
        XCTAssertTrue(exists(young), "entries younger than the minimum age are kept")
    }

    func testPurgeKeepsEntryReferencedThroughDifferentPathSpelling() throws {
        let service = makeService()
        try makeDrop(entry: "SYMLINKED")
        try makeDrop(entry: "CASED")

        let alias = fixtureRoot.appendingPathComponent("DropAlias", isDirectory: true)
        try fileManager.createSymbolicLink(at: alias, withDestinationURL: dropRoot)
        let viaAlias = alias.appendingPathComponent("SYMLINKED/file.bin")
        // A reference whose prefix does not match at all still protects the entry by name.
        let differentCase = URL(fileURLWithPath: "/Volumes/Other/temporarydrop/cased/file.bin")

        let removed = service.cleanupOrphanedTemporaryDropFiles(referencedURLs: [viaAlias, differentCase])

        XCTAssertEqual(removed, 0)
        XCTAssertTrue(exists(dropRoot.appendingPathComponent("SYMLINKED/file.bin")))
        XCTAssertTrue(exists(dropRoot.appendingPathComponent("CASED/file.bin")))
    }

    func testPurgeIgnoresFilesOutsideTheDropRoot() throws {
        let service = makeService()
        let outside = try makeDrop(entry: "E1", in: outsideRoot)
        let temp = try makeDrop(entry: "T1", in: tempRoot)

        service.cleanupOrphanedTemporaryDropFiles(referencedURLs: [])

        XCTAssertTrue(exists(outside))
        XCTAssertTrue(exists(temp))
    }

    func testPurgeWithMissingRootIsNoOp() throws {
        try fileManager.removeItem(at: dropRoot)
        XCTAssertEqual(makeService().cleanupOrphanedTemporaryDropFiles(referencedURLs: []), 0)
    }

    func testPurgeMinimumAgeOverride() throws {
        // Default minimum age (3 days) keeps a 2-day-old orphan...
        let service = makeService(minimumAge: 3 * 24 * 60 * 60)
        let orphan = try makeDrop(entry: "ORPHAN")
        XCTAssertEqual(service.cleanupOrphanedTemporaryDropFiles(referencedURLs: []), 0)
        XCTAssertTrue(exists(orphan))

        // ...while the shorter Settings override removes it.
        XCTAssertEqual(service.cleanupOrphanedTemporaryDropFiles(referencedURLs: [], minimumAge: 60), 1)
        XCTAssertFalse(exists(orphan))
    }

    // MARK: - Usage (Settings)

    func testUsageCountsEntriesAndBytes() throws {
        let service = makeService()
        XCTAssertEqual(service.temporaryDropUsage().entryCount, 0)
        try makeDrop(entry: "A")
        try makeDrop(entry: "B")

        let usage = service.temporaryDropUsage()
        XCTAssertEqual(usage.entryCount, 2)
        XCTAssertGreaterThan(usage.bytes, 0)
    }

    // MARK: - Temporary directory purge

    func testAppTemporaryEntryNames() {
        XCTAssertTrue(TemporaryFileStorageService.isAppTemporaryEntryName(UUID().uuidString))
        XCTAssertTrue(TemporaryFileStorageService.isAppTemporaryEntryName("zip_\(UUID().uuidString)"))
        XCTAssertFalse(TemporaryFileStorageService.isAppTemporaryEntryName("com.apple.SwiftUI.filePromises"))
        XCTAssertFalse(TemporaryFileStorageService.isAppTemporaryEntryName("zip_notauuid"))
    }

    func testTemporaryDirectoryPurgeOnlyTouchesOwnOldUnreferencedEntries() throws {
        let service = makeService()
        let referenced = try makeDrop(entry: UUID().uuidString, in: tempRoot)
        let orphan = try makeDrop(entry: UUID().uuidString, in: tempRoot)
        let zipOrphan = try makeDrop(entry: "zip_\(UUID().uuidString)", in: tempRoot)
        let young = try makeDrop(entry: UUID().uuidString, in: tempRoot, aged: false)
        let foreign = try makeDrop(entry: "com.apple.SomethingElse", in: tempRoot)

        let removed = service.cleanupOrphanedTemporaryDirectoryFiles(referencedURLs: [referenced])

        XCTAssertEqual(removed, 2)
        XCTAssertTrue(exists(referenced))
        XCTAssertFalse(exists(orphan))
        XCTAssertFalse(exists(zipOrphan))
        XCTAssertTrue(exists(young))
        XCTAssertTrue(exists(foreign), "names the service did not create are never touched")
        XCTAssertTrue(exists(dropRoot), "the TemporaryDrop root is not inside the temp root")
    }

    // MARK: - Deferred removal

    func testDeferredRemovalDeletesUnreferencedCopy() async throws {
        let file = try makeDrop(entry: "E1")
        makeService().scheduleTemporaryDropRemoval(at: file)

        try await waitUntil { !self.exists(file) }
        XCTAssertFalse(exists(dropRoot.appendingPathComponent("E1")))
    }

    func testDeferredRemovalKeepsCopyThatIsReferencedAgain() async throws {
        let file = try makeDrop(entry: "E1")
        let checked = expectation(description: "reference checked")
        makeService().scheduleTemporaryDropRemoval(at: file) { _ in
            checked.fulfill()
            return true
        }

        await fulfillment(of: [checked], timeout: 5)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertTrue(exists(file))
    }

    func testDeferredRemovalIgnoresFilesOutsideDropRoot() async throws {
        let outside = try makeDrop(entry: "E1", in: outsideRoot)
        makeService().scheduleTemporaryDropRemoval(at: outside)

        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(exists(outside))
    }

    private func waitUntil(timeout: TimeInterval = 5, _ condition: @escaping () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                XCTFail("condition not met within \(timeout)s")
                return
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }
}
