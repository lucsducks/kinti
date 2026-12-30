//
//  NotesViews.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import Defaults
import KeyboardShortcuts
import SwiftUI

// MARK: - Writing

struct QuickNoteField: View {
    @ObservedObject var controller: QuickNoteController
    /// On the field of the Notes section, which is already drawn.
    var isInline = false

    var body: some View {
        if isInline {
            HStack(spacing: 10) {
                QuickNoteTextField(controller: controller)
                preview
            }
            .padding(.horizontal, 13)
            .frame(maxWidth: .infinity)
            .frame(height: NotesTabView.fieldHeight)
            .preferredColorScheme(.dark)
        } else {
            HStack(spacing: 10) {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(AgentStyle.secondaryText)
                    .accessibilityHidden(true)
                QuickNoteTextField(controller: controller)
                preview
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: NotchCard.contentHeight - 8)
            .padding(.bottom, 8)
            .notchEntrance()
            .preferredColorScheme(.dark)
        }
    }

    /// What Return is going to do.
    @ViewBuilder
    private var preview: some View {
        if controller.couldNotSave {
            Text("Could not be saved")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(AgentTint.failed.color)
                .fixedSize()
        } else {
            // Once a minute, for "in 10 minutes" moves on while one is writing.
            TimelineView(.everyMinute) { _ in
                let preview = QuickEntryPreview(controller.entry)
                HStack(spacing: 5) {
                    Image(systemName: preview.symbol)
                        .font(.system(size: 11, weight: .semibold))
                    Text(preview.text)
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                    Image(systemName: "return")
                        .font(.system(size: 10, weight: .semibold))
                        .opacity(0.7)
                }
                .foregroundStyle(preview.isCountdown ? .white : AgentStyle.secondaryText)
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Return saves: \(preview.text)")
            }
        }
    }
}

/// The panel gives it the keyboard itself. SwiftUI's focus is asked for before
/// the panel has any, and is then lost: keys went to the panel and nowhere else.
struct QuickNoteTextField: NSViewRepresentable {
    @ObservedObject var controller: QuickNoteController

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: controller.text)
        field.delegate = context.coordinator
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 14)
        field.textColor = .white
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.placeholderAttributedString = NSAttributedString(
            string: NotesTabView.placeholder,
            attributes: [.foregroundColor: NSColor.white.withAlphaComponent(0.5), .font: NSFont.systemFont(ofSize: 14)]
        )
        field.setAccessibilityLabel(String(localized: "Quick note"))
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        if field.stringValue != controller.text { field.stringValue = controller.text }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        private let controller: QuickNoteController

        init(controller: QuickNoteController) { self.controller = controller }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            MainActor.assumeIsolated { controller.text = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            MainActor.assumeIsolated {
                switch selector {
                case #selector(NSResponder.insertNewline(_:)): controller.submit()
                case #selector(NSResponder.cancelOperation(_:)): controller.cancel()
                default: return false
                }
                return true
            }
        }
    }
}

struct QuickEntryPreview: Equatable {
    let symbol: String
    let text: String
    let isCountdown: Bool

    init(_ entry: QuickEntry, now: Date = .now) {
        switch entry {
        case .note:
            symbol = "note.text"
            text = String(localized: "Note")
            isCountdown = false
        case .countdown(let kind, let title, let end):
            symbol = Countdown(kind: kind, title: title, end: end).symbol
            let detail = kind == .timer
                ? Duration.seconds(end.timeIntervalSince(now).rounded())
                    .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
                : Countdown.time(end, now: now)
            text = "\(Countdown.name(of: kind)) · \(detail)"
            isCountdown = true
        }
    }
}

// MARK: - Section

/// First the field, then the timers that run and the notes.
struct NotesTabView: View {
    static let fieldHeight: CGFloat = 36
    static let fieldMargin: CGFloat = 5

    static var placeholder: String {
        Defaults[.timersEnabled] ? String(localized: "Write a note or “alarm at 3 pm”…") : String(localized: "Write a note…")
    }

    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject private var store = NotesStore.shared
    @ObservedObject private var coordinator = BoringViewCoordinator.shared
    @ObservedObject private var clipboard = ClipboardManager.shared
    @ObservedObject private var countdowns = CountdownCenter.shared
    @ObservedObject private var quickNote = QuickNoteController.shared
    @Default(.clipboardEnabled) private var hasClipboard
    @Default(.timersEnabled) private var hasTimers

    private var isWriting: Bool { quickNote.session?.isInline == true && quickNote.session?.screenUUID == vm.screenUUID }

    var body: some View {
        Group {
            if coordinator.isScreenLocked {
                NotesEmptyState(title: "Hidden while the Mac is locked")
            } else if hasClipboard, clipboard.isShown {
                ClipboardView()
                    .padding(.top, Self.fieldMargin)
            } else {
                VStack(spacing: 0) {
                    field
                        .padding(.vertical, Self.fieldMargin)
                        .notchEntrance()
                    list
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Scrolling the list must not count as the gesture that closes the notch.
        .onHover { vm.isHoveringCalendar = $0 }
        .onChange(of: isWriting) { _, isWriting in vm.isPopoverActive = isWriting }
        .onDisappear {
            vm.isHoveringCalendar = false
            guard isWriting else { return }
            quickNote.cancelInline()
            vm.isPopoverActive = false
        }
    }

    /// Looks like the field, which comes on top of it in a panel that can have the keyboard.
    private var field: some View {
        HStack(spacing: 8) {
            Text(verbatim: Self.placeholder)
                .font(.system(size: 14))
                .foregroundStyle(AgentStyle.secondaryText)
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { quickNote.open(on: vm) }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("New note")
                .accessibilityAction(.default) { quickNote.open(on: vm) }
            if hasTimers {
                Button { withAnimation(NotchMotion.change) { coordinator.currentView = .timer } } label: {
                    Image(systemName: "timer")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(AgentStyle.secondaryText)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Timers and alarms")
                .accessibilityLabel("Timers and alarms")
            }
        }
        .opacity(isWriting ? 0 : 1)
        .padding(.leading, 13)
        .padding(.trailing, 7)
        .frame(height: Self.fieldHeight)
        .background(.white.opacity(isWriting ? 0.13 : 0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private var list: some View {
        if store.notes.isEmpty, countdowns.countdowns.isEmpty {
            NotesEmptyState(title: "No notes yet", detail: shortcutHint)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(countdowns.countdowns) { CountdownRow(countdown: $0) }
                    ForEach(store.notes) { note in
                        NoteRow(note: note) { quickNote.open(on: vm, editing: note) }
                    }
                }
            }
            .scrollIndicators(.never)
            .notchEntrance(step: 1)
        }
    }

    private var shortcutHint: LocalizedStringKey {
        if let shortcut = KeyboardShortcuts.getShortcut(for: .quickNote) {
            return "Press \(shortcut.description) in any app to write one"
        }
        return "Set a shortcut in Settings to write one from any app"
    }
}

/// What a list says when there is nothing in it.
struct NotesEmptyState: View {
    let title: LocalizedStringKey
    var detail: LocalizedStringKey?

    var body: some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
            if let detail {
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(AgentStyle.secondaryText)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .notchEntrance(step: 1)
    }
}

struct NoteRow: View {
    /// Three of them fit below the field, with room to spare.
    static let height: CGFloat = 28

    let note: QuickNote
    let edit: () -> Void
    @State private var isHovering = false
    @State private var wasCopied = false

    /// The whole note in one line.
    private var line: String { note.text.split(whereSeparator: \.isNewline).joined(separator: " ") }

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: line)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(perform: edit)
                .help(Text(verbatim: note.text))
            if isHovering || wasCopied {
                NotchIconButton(symbol: wasCopied ? "checkmark" : "doc.on.doc", label: "Copy", action: copy)
                NotchIconButton(symbol: "pencil", label: "Edit", action: edit)
                NotchIconButton(symbol: "trash", label: "Delete", action: delete)
            } else {
                Text(verbatim: AgentStyle.age(since: note.edited, now: .now))
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(AgentStyle.secondaryText)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 13)
        .frame(height: Self.height)
        .background(.white.opacity(isHovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 9))
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: note.text))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, edit)
        .accessibilityAction(named: "Copy", copy)
        .accessibilityAction(named: "Delete", delete)
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(note.text, forType: .string)
        wasCopied = true
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            wasCopied = false
        }
    }

    private func delete() {
        withAnimation(NotchMotion.quick) { NotesStore.shared.delete(note.id) }
    }
}
