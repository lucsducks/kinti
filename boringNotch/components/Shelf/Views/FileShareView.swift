//
//  FileShareView.swift
//  boringNotch
//
//  Created by Alexander on 2025-09-24.
//

import AppKit
import Defaults
import SwiftUI
import UniformTypeIdentifiers

struct FileShareView: View {
    let dropInteraction: DropInteractionState
    @StateObject private var quickShare = QuickShareService.shared
    @Default(.quickShareProvider) var quickShareProvider: String

    @State private var hostView: NSView?
    @State private var interactionNonce: UUID = .init()
    @State private var isProcessing = false
    @State private var isHovering = false

    private var selectedProvider: QuickShareProvider {
        quickShare.availableProviders.first(where: { $0.id == quickShareProvider }) ?? .systemShareMenu
    }

    var body: some View {
        @Bindable var interaction = dropInteraction

        dropArea
            .background(NSViewHost(view: $hostView))
            .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data, .image], isTargeted: $interaction.dropZoneTargeting) { providers in
                interactionNonce = .init()
                interaction.dropEvent = true
                Task { await handleDrop(providers) }
                return true
            }
            .onTapGesture {
                Task {
                    await handleClick()
                }
            }
    }

    private var dropArea: some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.white.opacity(dropInteraction.dropZoneTargeting ? 0.2 : isHovering ? 0.12 : 0.08))
                if dropInteraction.dropZoneTargeting {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(.white.opacity(0.8), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [7, 6]))
                }
                if isProcessing || quickShare.isPickerOpen {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                        .controlSize(.small)
                } else {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 21, weight: .regular))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .frame(width: ShelfView.tileSize.width, height: ShelfView.tileSize.height)
            Text(selectedProvider.id)
                .font(.system(size: 12))
                .foregroundStyle(AgentStyle.secondaryText)
                .lineLimit(1)
        }
        .frame(width: ShelfView.tileSize.width)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .animation(NotchMotion.quick, value: dropInteraction.dropZoneTargeting)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Actions

    private func handleDrop(_ providers: [NSItemProvider]) async {
        isProcessing = true
        defer { isProcessing = false }
        await quickShare.shareDroppedFiles(providers, using: selectedProvider, from: hostView)
    }

    private func handleClick() async {
        await quickShare.showFilePicker(for: selectedProvider, from: hostView)
    }
}

// MARK: - Host NSView extractor for anchoring share sheet

private struct NSViewHost: NSViewRepresentable {
    @Binding var view: NSView?

    func makeNSView(context: Context) -> NSView {
        let v = NSView(frame: .zero)
        DispatchQueue.main.async { self.view = v }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { self.view = nsView }
    }
}
