//
//  NotesTests.swift
//  boringNotchTests
//
//  Whatever happens, no text gets lost.
//

import Defaults
import XCTest

@testable import boringNotch

@MainActor
final class NotesTests: XCTestCase {
    private final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
    }

    private struct Silence: CountdownSound {
        func play(repeating: Bool) {}
        func stop() {}
    }

    private let clock = Clock()
    private var folder = URL(fileURLWithPath: "/")
    private var url: URL { folder.appendingPathComponent("notes.json") }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        Defaults[.timersEnabled] = true
    }

    override func tearDown() async throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        try? FileManager.default.removeItem(at: folder)
        Defaults.reset(.timersEnabled)
    }

    private func makeStore() -> NotesStore {
        let clock = clock
        return NotesStore(file: JSONFile(url: url), now: { clock.now })
    }

    private func makeController(_ store: NotesStore) -> (QuickNoteController, CountdownCenter) {
        let clock = clock
        let center = CountdownCenter(
            file: JSONFile(url: folder.appendingPathComponent("countdowns.json")), sound: Silence(), now: { clock.now }
        )
        return (QuickNoteController(store: store, countdowns: center, now: { clock.now }), center)
    }

    func testNotesAreOnDiskAtOnce() {
        let store = makeStore()
        XCTAssertTrue(store.add("uno"))
        clock.now += 1
        XCTAssertTrue(store.add("dos"))
        let again = makeStore()
        again.load()
        XCTAssertEqual(again.notes.map(\.text), ["dos", "uno"])
        XCTAssertEqual(again.notes, store.notes)
    }

    func testAddingBeforeLoadingKeepsWhatWasThere() {
        makeStore().add("antes")
        let store = makeStore()
        store.add("después")
        XCTAssertEqual(store.notes.map(\.text), ["después", "antes"])
    }

    func testEditAndUndoDelete() {
        let store = makeStore()
        for text in ["uno", "dos", "tres"] {
            store.add(text)
            clock.now += 1
        }
        let middle = store.notes[1]
        store.edit(middle.id, text: "dos!")
        store.delete(middle.id)
        XCTAssertEqual(store.notes.map(\.text), ["tres", "uno"])
        store.undoDelete()
        XCTAssertEqual(store.notes.map(\.text), ["tres", "dos!", "uno"])
        XCTAssertNil(store.deleted)
        let again = makeStore()
        again.load()
        XCTAssertEqual(again.notes, store.notes)
    }

    func testEditingADeletedNoteKeepsTheText() {
        let store = makeStore()
        store.add("uno")
        let id = store.notes[0].id
        store.delete(id)
        store.edit(id, text: "uno, corregido")
        XCTAssertEqual(store.notes.map(\.text), ["uno, corregido"])
    }

    func testUnreadableFileIsMovedAside() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{".utf8).write(to: url)
        makeStore().add("nueva")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertEqual(names.count, 2)
        XCTAssertTrue(names.contains { $0.hasPrefix("notes-unreadable-") })
    }

    func testWhenItCannotBeSavedTheTextStaysInTheField() throws {
        let store = makeStore()
        store.add("uno")
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        let (controller, _) = makeController(store)
        controller.begin()
        controller.text = "importante"
        controller.submit()
        XCTAssertNotNil(controller.session)
        XCTAssertEqual(controller.text, "importante")
        XCTAssertTrue(controller.couldNotSave)
        XCTAssertEqual(store.notes.map(\.text), ["uno"])
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        controller.submit()
        XCTAssertNil(controller.session)
        XCTAssertEqual(store.notes.map(\.text), ["importante", "uno"])
    }

    func testEscapeKeepsTheDraftForAWhile() {
        let (controller, _) = makeController(makeStore())
        controller.begin()
        controller.text = "a medias"
        controller.cancel()
        XCTAssertNil(controller.session)
        clock.now += 60
        controller.begin()
        XCTAssertEqual(controller.text, "a medias")
        controller.cancel()
        clock.now += QuickNoteController.draftLifetime + 1
        controller.begin()
        XCTAssertEqual(controller.text, "")
    }

    func testDraftsOfNotesDoNotMix() {
        let store = makeStore()
        store.add("guardada")
        let (controller, _) = makeController(store)
        controller.begin()
        controller.text = "nueva"
        controller.cancel()
        controller.begin(editing: store.notes[0])
        XCTAssertEqual(controller.text, "guardada")
        controller.text = "guardada y cambiada"
        controller.submit()
        controller.begin()
        XCTAssertEqual(controller.text, "nueva")
        XCTAssertEqual(store.notes.map(\.text), ["guardada y cambiada"])
    }

    func testReturnCreatesWhatTheFieldAnnounces() {
        let store = makeStore()
        let (controller, center) = makeController(store)
        controller.begin()
        controller.text = "temporizador 10 min"
        XCTAssertTrue(QuickEntryPreview(controller.entry, now: clock.now).text.contains("10"))
        controller.submit()
        XCTAssertEqual(center.countdowns.map(\.end), [clock.now + 600])
        XCTAssertTrue(store.notes.isEmpty)

        Defaults[.timersEnabled] = false
        controller.begin()
        controller.text = "temporizador 10 min"
        controller.submit()
        XCTAssertEqual(store.notes.map(\.text), ["temporizador 10 min"])

        controller.begin()
        controller.text = "  "
        controller.submit()
        XCTAssertNil(controller.session)
        XCTAssertEqual(store.notes.count, 1)
    }

    func testFieldIsBelowTheHardwareNotch() {
        let frame = QuickNoteController.panelFrame(on: CGRect(x: 0, y: 0, width: 1_512, height: 982), closedHeight: 33)
        XCTAssertEqual(frame.midX, 756)
        XCTAssertEqual(frame.maxY, 982 - 33)
        XCTAssertEqual(frame.height, NotchCard.contentHeight)
    }
}
