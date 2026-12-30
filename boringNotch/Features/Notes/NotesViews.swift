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

    var body: some View {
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
                .foregroundStyle(preview.isCountdown ? Countdown.tint : AgentStyle.secondaryText)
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
            string: String(localized: "A note, or “alarm at 3 pm”"),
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

// MARK: - Tab

struct NotesTabView: View {
    static let titleHeight: CGFloat = 21

    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject private var store = NotesStore.shared
    @ObservedObject private var coordinator = BoringViewCoordinator.shared
    @ObservedObject private var clipboard = ClipboardManager.shared
    @Default(.clipboardEnabled) private var hasClipboard

    private var showsClipboard: Bool { hasClipboard && clipboard.isShown }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if hasClipboard {
                    section("Notes", isClipboard: false)
                    section("Clipboard", isClipboard: true)
                } else {
                    Text("Notes")
                        .foregroundStyle(AgentStyle.secondaryText)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 8)
                if showsClipboard {
                    if !clipboard.items.isEmpty, !coordinator.isScreenLocked {
                        titleButton("Erase All", symbol: "trash") { withAnimation(NotchMotion.quick) { clipboard.clear() } }
                    }
                } else {
                    if store.deleted != nil {
                        Text("Note deleted")
                            .foregroundStyle(AgentStyle.secondaryText)
                        titleButton("Undo", symbol: "arrow.uturn.backward") { store.undoDelete() }
                    }
                    titleButton("New note", symbol: "plus") { QuickNoteController.shared.open(on: vm) }
                }
            }
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1)
            .frame(height: 15)
            .frame(height: Self.titleHeight, alignment: .top)
            .notchEntrance()

            if coordinator.isScreenLocked {
                NotesEmptyState(title: "Hidden while the Mac is locked")
            } else if showsClipboard {
                ClipboardView()
            } else if store.notes.isEmpty {
                NotesEmptyState(title: "No notes yet", detail: shortcutHint)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(store.notes) { note in
                            NoteRow(note: note) { QuickNoteController.shared.open(on: vm, editing: note) }
                        }
                    }
                }
                .scrollIndicators(.never)
                .notchEntrance(step: 1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(NotchMotion.quick, value: store.deleted)
    }

    private var shortcutHint: LocalizedStringKey {
        if let shortcut = KeyboardShortcuts.getShortcut(for: .quickNote) {
            return "Press \(shortcut.description) in any app to write one"
        }
        return "Set a shortcut in Settings to write one from any app"
    }

    private func section(_ title: LocalizedStringKey, isClipboard: Bool) -> some View {
        let isSelected = clipboard.isShown == isClipboard
        return Button { withAnimation(NotchMotion.quick) { clipboard.isShown = isClipboard } } label: {
            Text(title)
                .foregroundStyle(isSelected ? .white : AgentStyle.secondaryText)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isHeader, .isSelected] : [])
    }

    private func titleButton(_ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.white)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                    .font(.system(size: 11))
                    .foregroundStyle(AgentStyle.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .notchEntrance(step: 1)
    }
}

struct NoteRow: View {
    static let height: CGFloat = 27

    let note: QuickNote
    let edit: () -> Void
    @State private var isHovering = false
    @State private var wasCopied = false

    /// The whole note in one line.
    private var line: String { note.text.split(whereSeparator: \.isNewline).joined(separator: " ") }

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: line)
                .font(.system(size: 13))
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
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(AgentStyle.secondaryText)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 6)
        .frame(height: Self.height)
        .background(.white.opacity(isHovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 7))
        .padding(.horizontal, -6)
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
