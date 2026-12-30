//
//  QuickNoteTypingTests.swift
//  boringNotchTests
//
//  Opens the real panel the way the app does and types into it with key
//  events. It has the keyboard for a moment, so each test waits until nobody
//  has typed for a while.
//

import AppKit
import Defaults
import SwiftUI
import XCTest

@testable import boringNotch

@MainActor
final class QuickNoteTypingTests: XCTestCase {
    private struct Silence: CountdownSound {
        func play(repeating: Bool) {}
        func stop() {}
    }

    private var folder = URL(fileURLWithPath: "/")
    private var store: NotesStore!
    private var center: CountdownCenter!
    private var controller: QuickNoteController!
    private var notchWindow: NSWindow?

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = NotesStore(file: JSONFile(url: folder.appendingPathComponent("notes.json")))
        center = CountdownCenter(file: JSONFile(url: folder.appendingPathComponent("countdowns.json")), sound: Silence())
        controller = QuickNoteController(store: store, countdowns: center)
        BoringViewCoordinator.shared.firstLaunch = false
        // Xcode brings the host to the front; Kinti never is.
        if NSApp.isActive {
            NSApp.hide(nil)
            for _ in 0..<40 where NSApp.isActive { try await Task.sleep(for: .milliseconds(50)) }
            NSApp.unhideWithoutActivation()
        }
        for _ in 0..<120 {
            if CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) > 4 { return }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw XCTSkip("someone is typing")
    }

    override func tearDown() async throws {
        controller?.cancel()
        notchWindow?.close()
        notchWindow = nil
        try? FileManager.default.removeItem(at: folder)
    }

    private func open(on model: BoringViewModel = BoringViewModel(camera: CameraModel()), editing note: QuickNote? = nil) async throws -> QuickNotePanel {
        controller.open(on: model, editing: note)
        let panel = try XCTUnwrap(controller.panel)
        // Works the same without being seen.
        panel.alphaValue = 0
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertTrue(panel.isKeyWindow)
        return panel
    }

    private func press(_ characters: String, code: UInt16 = 0, flags: NSEvent.ModifierFlags = [], in panel: NSWindow) throws {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = try XCTUnwrap(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: panel.windowNumber, context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: false, keyCode: code
            ))
            NSApp.sendEvent(event)
        }
    }

    private func type(_ text: String, in panel: NSWindow) async throws {
        for character in text { try press(String(character), in: panel) }
        try await Task.sleep(for: .milliseconds(30))
    }

    private func pressReturn(in panel: NSWindow) async throws {
        try press("\r", code: 36, in: panel)
        try await Task.sleep(for: .milliseconds(30))
    }

    private func pressEscape(in panel: NSWindow) async throws {
        try press("\u{1B}", code: 53, in: panel)
        try await Task.sleep(for: .milliseconds(30))
    }

    func testTypingAndReturnSaveANoteAndGiveTheKeyboardBack() async throws {
        let front = NSWorkspace.shared.frontmostApplication
        XCTAssertNotEqual(front, .current)
        let panel = try await open()
        XCTAssertEqual(NSWorkspace.shared.frontmostApplication, front, "another app stays in front")
        try await type("comprar pan", in: panel)
        XCTAssertEqual(controller.text, "comprar pan")
        try await pressReturn(in: panel)
        XCTAssertEqual(store.notes.map(\.text), ["comprar pan"])
        XCTAssertNil(controller.session)
        XCTAssertFalse(panel.isVisible)
        XCTAssertFalse(panel.isKeyWindow)
        XCTAssertNil(NSApp.keyWindow)
        XCTAssertEqual(NSWorkspace.shared.frontmostApplication, front)
    }

    func testReturnStartsATimer() async throws {
        let panel = try await open()
        try await type("temporizador 10 min", in: panel)
        try await pressReturn(in: panel)
        XCTAssertEqual(center.countdowns.map(\.kind), [.timer])
        XCTAssertTrue(store.notes.isEmpty)
    }

    func testEscapeKeepsTheDraft() async throws {
        var panel = try await open()
        try await type("a medias", in: panel)
        try await pressEscape(in: panel)
        XCTAssertNil(controller.session)
        XCTAssertFalse(panel.isVisible)
        XCTAssertTrue(store.notes.isEmpty)
        panel = try await open()
        XCTAssertEqual(controller.text, "a medias")
        // Goes on at the end.
        try await type(" y más", in: panel)
        XCTAssertEqual(controller.text, "a medias y más")
    }

    func testEditingANote() async throws {
        XCTAssertTrue(store.add("uno"))
        let panel = try await open(editing: store.notes[0])
        try await type(" dos", in: panel)
        try await pressReturn(in: panel)
        XCTAssertEqual(store.notes.map(\.text), ["uno dos"])
    }

    /// From the Notes tab: the pointer leaves the notch, which closes below the field.
    func testTheNotchMayCloseMeanwhile() async throws {
        let model = BoringViewModel(camera: CameraModel())
        let window = BoringNotchSkyLightWindow(
            contentRect: CGRect(origin: CGPoint(x: -4_000, y: 0), size: windowSize),
            styleMask: [.borderless, .nonactivatingPanel, .utilityWindow, .hudWindow], backing: .buffered, defer: false
        )
        window.contentView = NSHostingView(rootView: ContentView().environmentObject(model))
        window.orderFrontRegardless()
        notchWindow = window
        XCTAssertTrue(model.open())
        BoringViewCoordinator.shared.currentView = .notes
        try await Task.sleep(for: .milliseconds(200))

        let panel = try await open(on: model)
        try await type("sigo ", in: panel)
        model.close()
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertTrue(panel.isKeyWindow)
        try await type("aquí", in: panel)
        XCTAssertEqual(controller.text, "sigo aquí")
        BoringViewCoordinator.shared.currentView = .home
    }

    /// The system does that now and then, a moment after the panel was opened.
    func testLosingTheKeyboardForNoReasonDoesNotCloseIt() async throws {
        controller.didUserAct = { false }
        let panel = try await open()
        try await type("a me", in: panel)
        panel.resignKey()
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertNotNil(controller.session)
        XCTAssertTrue(panel.isKeyWindow)
        try await type("dias", in: panel)
        XCTAssertEqual(controller.text, "a medias")
    }

    func testLosingTheKeyboardToTheUserKeepsTheDraft() async throws {
        let panel = try await open()
        try await type("a medias", in: panel)
        controller.didUserAct = { true }
        panel.resignKey()
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(controller.session)
        XCTAssertFalse(panel.isVisible)
        controller.begin()
        XCTAssertEqual(controller.text, "a medias")
    }

    func testCommandKeysEdit() async throws {
        let panel = try await open()
        try await type("abc", in: panel)
        try press("a", flags: .command, in: panel)
        try await type("z", in: panel)
        XCTAssertEqual(controller.text, "z")
    }
}
