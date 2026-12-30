//
//  ClipboardView.swift
//  boringNotch
//
//  The clipboard history in the Notes tab: click an item to copy it again.
//

import SwiftUI

struct ClipboardView: View {
    @ObservedObject var clipboard = ClipboardManager.shared

    var body: some View {
        if clipboard.access != .allowed {
            VStack(spacing: 5) {
                NotesEmptyState(
                    title: "macOS does not let Kinti see what you copy",
                    detail: "Choose Allow for Kinti in Paste from Other Apps"
                )
                .frame(height: 34)
                Button("Open System Settings") { ClipboardManager.openSystemSettings() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear(perform: clipboard.refreshAccess)
        } else if clipboard.items.isEmpty {
            NotesEmptyState(title: "Nothing copied yet", detail: "Text you copy from now on shows up here")
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(clipboard.items) { ClipboardRow(item: $0, clipboard: clipboard) }
                    Button("Erase All") { withAnimation(NotchMotion.quick) { clipboard.clear() } }
                        .buttonStyle(.plain)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AgentStyle.secondaryText)
                        .frame(height: ClipboardRow.height)
                }
            }
            .scrollIndicators(.never)
            .notchEntrance(step: 1)
        }
    }
}

struct ClipboardRow: View {
    static let height: CGFloat = 32

    let item: ClipboardItem
    let clipboard: ClipboardManager

    @State private var isHovering = false
    @State private var wasCopied = false

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: line)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(perform: copy)
                .help("Click to copy it again")
            if wasCopied {
                Text("Copied")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
            } else if isHovering {
                NotchIconButton(symbol: "doc.on.doc", label: "Copy", action: copy)
                NotchIconButton(symbol: "trash", label: "Delete", action: delete)
            } else {
                Text(verbatim: AgentStyle.age(since: item.date, now: .now))
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(AgentStyle.secondaryText)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 13)
        .frame(height: ClipboardRow.height)
        .background(.white.opacity(isHovering ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 9))
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: line))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, copy)
        .accessibilityAction(named: "Delete", delete)
    }

    /// The beginning of it in one line.
    private var line: String {
        item.text.prefix(300).split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ⏎ ")
    }

    private func copy() {
        wasCopied = true
        Task {
            // Long enough to see which one it was, before it moves to the top.
            try? await Task.sleep(for: .milliseconds(700))
            wasCopied = false
        }
        withAnimation(NotchMotion.quick) { clipboard.copy(item) }
    }

    private func delete() {
        withAnimation(NotchMotion.quick) { clipboard.remove(item) }
    }
}
