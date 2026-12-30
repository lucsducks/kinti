//
//  ScreenshotShelfTests.swift
//  boringNotchTests
//
//  With made-up pictures in a temporary folder and a shelf that is not saved.
//

import AppKit
import Defaults
import XCTest
@testable import boringNotch

@MainActor
final class ScreenshotShelfTests: XCTestCase {
    private var folder: URL!
    private var previous: [String] = []

    override func setUp() async throws {
        previous = Defaults[.screenshotShelfItems]
        Defaults[.screenshotShelfItems] = []
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("capturas-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        Defaults[.screenshotShelfItems] = previous
        try? FileManager.default.removeItem(at: folder)
    }

    /// Written under a hidden name first, as macOS does.
    @discardableResult
    private func save(_ name: String, marked: Bool = true, created: Date? = nil) throws -> URL {
        let picture = NSImage(size: CGSize(width: 4, height: 4), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
        let png = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(picture.tiffRepresentation))?.representation(using: .png, properties: [:]))
        let hidden = folder.appendingPathComponent("." + name), url = folder.appendingPathComponent(name)
        try png.write(to: hidden)
        if marked {
            let mark = try PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0)
            XCTAssertEqual(mark.withUnsafeBytes { setxattr(hidden.path, ScreenshotFolderWatcher.mark, $0.baseAddress, mark.count, 0, 0) }, 0)
        }
        if let created { try FileManager.default.setAttributes([.creationDate: created], ofItemAtPath: hidden.path) }
        try FileManager.default.moveItem(at: hidden, to: url)
        return url
    }

    private func make() async throws -> (ScreenshotShelf, ShelfStateViewModel) {
        let shelf = ShelfStateViewModel(unsavedItems: []), folder = folder!
        let screenshots = ScreenshotShelf(shelf: shelf) { folder.path }
        screenshots.watch(folder)
        try await Task.sleep(for: .milliseconds(200))
        return (screenshots, shelf)
    }

    private func names(_ shelf: ShelfStateViewModel, count: Int) async throws -> [String] {
        for _ in 0..<60 where shelf.items.count < count { try await Task.sleep(for: .milliseconds(50)) }
        return shelf.items.compactMap { $0.fileURL?.lastPathComponent }
    }

    func testOnlyNewScreenshotsArrive() async throws {
        try save("before.png")
        let (screenshots, shelf) = try await make()
        try save("drawing.png", marked: false)
        try save("old.png", created: .now.addingTimeInterval(-86_400))
        try Data("x".utf8).write(to: folder.appendingPathComponent("notes.txt"))
        try save("Captura 1.png")
        let first = try await names(shelf, count: 1)
        XCTAssertEqual(first, ["Captura 1.png"])
        // Long enough for the others to have been given up on.
        try await Task.sleep(for: .milliseconds(4_600))
        try save("Captura 2.png")
        let second = try await names(shelf, count: 2)
        XCTAssertEqual(second, ["Captura 1.png", "Captura 2.png"])
        screenshots.stop()
        try save("Captura 3.png")
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(shelf.items.count, 2)
    }

    func testKeepsTheLastOnesAndNeverTouchesTheFiles() async throws {
        let (screenshots, shelf) = try await make()
        defer { screenshots.stop() }
        let own = ShelfItem(kind: .text(string: "put here on purpose"))
        shelf.add([own])
        let count = ScreenshotShelf.maximumItems + 2
        for index in 0..<count {
            try save("c\(index).png")
            for _ in 0..<80 where !shelf.items.contains(where: { $0.fileURL?.lastPathComponent == "c\(index).png" }) {
                try await Task.sleep(for: .milliseconds(50))
            }
        }
        let kept = try await names(shelf, count: ScreenshotShelf.maximumItems + 1)
        XCTAssertEqual(kept, (2..<count).map { "c\($0).png" })
        XCTAssertTrue(shelf.items.contains(own))
        shelf.items.forEach(shelf.remove)
        XCTAssertTrue(shelf.isEmpty)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, count)
    }

    func testSaysWhenMacOSSavesThemElsewhere() async throws {
        let folder = folder!
        let screenshots = ScreenshotShelf(shelf: ShelfStateViewModel(unsavedItems: [])) { "/elsewhere" }
        screenshots.watch(folder)
        try await Task.sleep(for: .milliseconds(100))
        guard case .savedElsewhere(let current, _) = screenshots.status else { return XCTFail("\(screenshots.status)") }
        XCTAssertEqual(current.path, "/elsewhere")
        screenshots.watch(folder.appendingPathComponent("gone"))
        XCTAssertEqual(screenshots.status, .folderUnavailable)
    }
}
