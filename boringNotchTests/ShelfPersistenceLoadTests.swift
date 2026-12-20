//
//  ShelfPersistenceLoadTests.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  The TemporaryDrop purge only runs when `load()` reports a complete read.
//  These tests pin down which persistence states count as complete (#1744).
//

import XCTest
@testable import boringNotch

final class ShelfPersistenceLoadTests: XCTestCase {

    private var fixtureRoot: URL!
    private var fileURL: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        fixtureRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShelfPersistenceLoadTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: fixtureRoot, withIntermediateDirectories: true)
        fileURL = fixtureRoot.appendingPathComponent("items.json")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: fixtureRoot)
        try super.tearDownWithError()
    }

    private var service: ShelfPersistenceService { ShelfPersistenceService(fileURL: fileURL) }

    private func write(_ json: String) throws {
        try Data(json.utf8).write(to: fileURL)
    }

    @MainActor
    func testMissingFileIsIncomplete() {
        let result = service.load()
        XCTAssertTrue(result.items.isEmpty)
        XCTAssertFalse(result.isComplete, "no file means we cannot know what is referenced")
    }

    @MainActor
    func testEmptyArrayIsComplete() throws {
        try write("[]")
        let result = service.load()
        XCTAssertTrue(result.items.isEmpty)
        XCTAssertTrue(result.isComplete)
    }

    @MainActor
    func testRoundTripIsComplete() throws {
        let items = [
            ShelfItem(kind: .text(string: "hello")),
            ShelfItem(kind: .link(url: URL(string: "https://example.com")!))
        ]
        service.save(items)

        let result = service.load()
        XCTAssertEqual(result.items.map(\.id), items.map(\.id))
        XCTAssertTrue(result.isComplete)
    }

    @MainActor
    func testNonArrayJSONIsIncomplete() throws {
        try write(#"{"not": "an array"}"#)
        XCTAssertFalse(service.load().isComplete)
    }

    @MainActor
    func testGarbageIsIncomplete() throws {
        try write("this is not json")
        let result = service.load()
        XCTAssertTrue(result.items.isEmpty)
        XCTAssertFalse(result.isComplete)
    }

    @MainActor
    func testOneCorruptItemKeepsTheRestButIsIncomplete() throws {
        let good = ShelfItem(kind: .text(string: "keep me"))
        service.save([good])
        let saved = try XCTUnwrap(String(data: Data(contentsOf: fileURL), encoding: .utf8))
        let trimmed = saved.trimmingCharacters(in: .whitespacesAndNewlines)
        try write(String(trimmed.dropLast()) + #", {"broken": true}]"#)

        let result = service.load()
        XCTAssertEqual(result.items.map(\.id), [good.id])
        XCTAssertFalse(result.isComplete, "a dropped item might have referenced a drop copy")
    }
}
