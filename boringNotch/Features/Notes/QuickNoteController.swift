//
//  QuickNoteController.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//
//  The field that comes down from the notch to write something. The notch
//  draws the shape; the field is in a panel of its own on top of it. That
//  panel has the keyboard without activating the app, and once it is gone the
//  app that was in front simply has it again.
//

import AppKit
import Combine
import Defaults
import KeyboardShortcuts
import SwiftUI

@MainActor
final class QuickNoteController: ObservableObject {
    static let shared = QuickNoteController(store: .shared, countdowns: .shared)

    struct Session: Equatable {
        /// nil for a new note.
        let noteID: UUID?
        let screenUUID: String?
        /// In the Notes section, where the open notch has a place for it.
        var isInline = false
    }

    /// What was typed is kept this long after it was put away.
    static let draftLifetime: TimeInterval = 5 * 60

    @Published private(set) var session: Session?
    @Published var text = "" {
        didSet { if text != oldValue { couldNotSave = false } }
    }
    @Published private(set) var couldNotSave = false

    private let store: NotesStore
    private let countdowns: CountdownCenter
    private let now: () -> Date
    private var drafts: [UUID?: (text: String, date: Date)] = [:]
    private(set) var panel: QuickNotePanel?
    private var cancellables = Set<AnyCancellable>()
    private var frontmostApplication: pid_t?
    private var retakes = 0
    /// More often than this someone else insists.
    static let maximumRetakes = 3
    /// Whether the keyboard went away because of something the user did just now.
    /// Replaced by tests.
    var didUserAct: () -> Bool = QuickNoteController.didUserActJustNow

    init(store: NotesStore, countdowns: CountdownCenter, now: @escaping () -> Date = { .now }) {
        self.store = store
        self.countdowns = countdowns
        self.now = now
    }

    /// - Parameter viewModel: Of the notch to use, asked for on every press.
    func followShortcut(viewModel: @escaping @MainActor () -> BoringViewModel?) {
        guard cancellables.isEmpty else { return }
        store.load()
        KeyboardShortcuts.onKeyDown(for: .quickNote) { [weak self] in
            MainActor.assumeIsolated {
                if let viewModel = viewModel() { self?.toggle(on: viewModel) }
            }
        }
        Defaults.publisher(.quickNotesEnabled)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] change in
                MainActor.assumeIsolated {
                    if change.newValue {
                        KeyboardShortcuts.enable(.quickNote)
                    } else {
                        KeyboardShortcuts.disable(.quickNote)
                        self?.cancel()
                    }
                }
            }
            .store(in: &cancellables)
        BoringViewCoordinator.shared.$isScreenLocked
            .sink { [weak self] isLocked in
                if isLocked { self?.cancel() }
            }
            .store(in: &cancellables)
    }

    // MARK: Opening

    /// Only what is written in the open notch, which is going away.
    func cancelInline() {
        if session?.isInline == true { cancel() }
    }

    private func toggle(on viewModel: BoringViewModel) {
        if session != nil { cancel() } else { open(on: viewModel) }
    }

    func open(on viewModel: BoringViewModel, editing note: QuickNote? = nil) {
        guard Defaults[.quickNotesEnabled], !BoringViewCoordinator.shared.isScreenLocked,
              let screen = viewModel.screenUUID.flatMap({ NSScreen.screen(withUUID: $0) }) ?? NSScreen.main
        else { return }
        cancel()
        let isInline = viewModel.notchState == .open && !Defaults[.compactMode] && BoringViewCoordinator.shared.currentView == .notes
        begin(editing: note, screenUUID: viewModel.screenUUID, isInline: isInline)
        let height = viewModel.effectiveClosedNotchHeight == 0 ? 10 : viewModel.effectiveClosedNotchHeight
        let frame = isInline
            ? Self.inlineFrame(on: screen.frame, closedHeight: height, closedWidth: viewModel.closedNotchSize.width)
            : Self.panelFrame(on: screen.frame, closedHeight: height)
        let panel = QuickNotePanel(controller: self, frame: frame, isInline: isInline)
        self.panel = panel
        frontmostApplication = NSWorkspace.shared.frontmostApplication?.processIdentifier
        retakes = 0
        panel.orderFrontRegardless()
        NotchSpaceManager.shared.notchSpace.windows.insert(panel)
        panel.makeKey()
        panel.focusField()
    }

    /// Right on the card the notch draws, below the hardware's notch.
    static func panelFrame(on screen: CGRect, closedHeight: CGFloat) -> CGRect {
        let width = NotchCard.quickNote.size(closedHeight: closedHeight).width - 2 * NotchCard.radii.top
        return CGRect(
            x: screen.midX - width / 2, y: screen.maxY - closedHeight - NotchCard.contentHeight,
            width: width, height: NotchCard.contentHeight
        )
    }

    /// Exactly on the field of the Notes section.
    static func inlineFrame(on screen: CGRect, closedHeight: CGFloat, closedWidth: CGFloat) -> CGRect {
        let width = NotchSizing.contentWidth(.notes, closedNotchWidth: closedWidth)
        let top = NotchSizing.headerHeight(closedHeight: closedHeight) + NotesTabView.fieldMargin
        return CGRect(
            x: screen.midX - width / 2, y: screen.maxY - top - NotesTabView.fieldHeight, width: width, height: NotesTabView.fieldHeight
        )
    }

    func begin(editing note: QuickNote? = nil, screenUUID: String? = nil, isInline: Bool = false) {
        let draft = drafts[note?.id].flatMap { now().timeIntervalSince($0.date) < Self.draftLifetime ? $0.text : nil }
        text = draft ?? note?.text ?? ""
        couldNotSave = false
        session = Session(noteID: note?.id, screenUUID: screenUUID, isInline: isInline)
    }

    // MARK: Closing

    /// What Return would make of the text.
    var entry: QuickEntry {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // A note stays a note, whatever is written in it.
        guard session?.noteID == nil, Defaults[.timersEnabled] else { return .note(trimmed) }
        return QuickEntryParser().parse(trimmed, now: now())
    }

    func submit() {
        guard let session else { return }
        switch entry {
        case .note(""):
            cancel()
            return
        case .note(let text):
            let isSaved = if let id = session.noteID { store.edit(id, text: text) } else { store.add(text) }
            guard isSaved else {
                couldNotSave = true
                return
            }
        case .countdown(let kind, let title, let end):
            countdowns.add(kind, title: title, end: end)
        }
        NotchAnnouncement.post(String(localized: "Saved"))
        drafts[session.noteID] = nil
        close()
    }

    /// Puts it away. What was typed is there again when it is opened soon.
    func cancel() {
        guard let session else { return }
        drafts[session.noteID] = text.isEmpty ? nil : (text, now())
        close()
    }

    private func close() {
        session = nil
        text = ""
        guard let panel else { return }
        // Before it goes, for losing the keyboard closes it too.
        self.panel = nil
        NotchSpaceManager.shared.notchSpace.windows.remove(panel)
        panel.orderOut(nil)
        panel.contentView = nil
    }

    fileprivate func panelDidResignKey(_ resigned: QuickNotePanel) {
        guard panel === resigned else { return }
        guard !didUserAct(), retakes < Self.maximumRetakes else {
            cancel()
            return
        }
        // The system also takes the keyboard back on its own, right after the panel got it.
        retakes += 1
        Task { @MainActor [weak self] in
            guard let self, panel === resigned, !resigned.isKeyWindow else { return }
            guard NSApp.keyWindow == nil,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == frontmostApplication
            else {
                cancel()
                return
            }
            // The field stays the first responder, with its cursor where it was.
            resigned.makeKey()
        }
    }

    /// A click elsewhere, or a shortcut like the one for Spotlight.
    private static func didUserActJustNow() -> Bool {
        [CGEventType.leftMouseDown, .rightMouseDown, .otherMouseDown, .flagsChanged].contains {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) < 1
        }
    }
}

// MARK: - Panel

final class QuickNotePanel: NSPanel {
    private weak var controller: QuickNoteController?

    init(controller: QuickNoteController, frame: CGRect, isInline: Bool = false) {
        self.controller = controller
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        // On top of the notch.
        level = .mainMenu + 4
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        appearance = NSAppearance(named: .darkAqua)
        collectionBehavior = [.fullScreenAuxiliary, .stationary, .canJoinAllSpaces, .ignoresCycle]
        sharingType = Defaults[.hideFromScreenRecording] ? .none : .readWrite
        contentView = NSHostingView(rootView: QuickNoteField(controller: controller, isInline: isInline))
    }

    /// Gives the keyboard to the field, with the cursor after what is there.
    func focusField() {
        contentView?.layoutSubtreeIfNeeded()
        guard let field = contentView?.firstDescendant(of: NSTextField.self), makeFirstResponder(field) else { return }
        field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        controller?.panelDidResignKey(self)
    }

    /// Escape.
    override func cancelOperation(_ sender: Any?) {
        controller?.cancel()
    }

    /// The menu bar belongs to another app, so its Edit menu does not help here.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let action: Selector? = switch (event.charactersIgnoringModifiers?.lowercased(), modifiers) {
        case ("x", .command): #selector(NSText.cut(_:))
        case ("c", .command): #selector(NSText.copy(_:))
        case ("v", .command): #selector(NSText.paste(_:))
        case ("a", .command): #selector(NSText.selectAll(_:))
        case ("z", .command): Selector(("undo:"))
        case ("z", [.command, .shift]): Selector(("redo:"))
        default: nil
        }
        if let action, firstResponder?.tryToPerform(action, with: self) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

private extension NSView {
    func firstDescendant<T: NSView>(of type: T.Type) -> T? {
        for view in subviews {
            if let found = view as? T ?? view.firstDescendant(of: type) { return found }
        }
        return nil
    }
}
