//
//  ShelfItemView.swift
//  boringNotch
//
//  Created by Alexander on 2025-09-24.
//

import SwiftUI
import AppKit
import Defaults

struct ShelfView: View {
    let dropInteraction: DropInteractionState
    let animation: Animation?
    @StateObject var shelfState = ShelfStateViewModel.shared
    @State private var isHoveringClearAll = false
    @State private var isConfirmingClearAll = false

    private let spacing: CGFloat = 8

    private var displayedItems: [ShelfItem] {
        Defaults[.reverseShelfOrdering] ? Array(shelfState.items.reversed()) : shelfState.items
    }

    var body: some View {
        @Bindable var interaction = dropInteraction

        ShelfQuickLookHost { quickLookService in
            HStack(spacing: 12) {
                FileShareView(dropInteraction: dropInteraction)
                    .aspectRatio(1, contentMode: .fit)
                panel(quickLookService: quickLookService)
                    .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], isTargeted: $interaction.dragDetectorTargeting) { providers in
                        handleDrop(providers: providers)
                    }
            }
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard !ShelfSelectionModel.shared.isDragging else { return false }
        dropInteraction.dropEvent = true
        shelfState.load(providers)
        return true
    }

    private func panel(quickLookService: QuickLookService) -> some View {
        RoundedRectangle(cornerRadius: 16)
            .stroke(
                dropInteraction.dragDetectorTargeting
                    ? Color.accentColor.opacity(0.9)
                    : Color.white.opacity(0.1),
                style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [10])
            )
            .overlay {
                ZStack {
                    ShelfBackgroundInteractionView()
                    content(quickLookService: quickLookService)
                        .padding()
                        .opacity(showsClearConfirmation ? 0 : 1)
                        .allowsHitTesting(!showsClearConfirmation)
                        .accessibilityHidden(showsClearConfirmation)
                    if showsClearConfirmation {
                        clearConfirmation(quickLookService: quickLookService)
                            .padding()
                    }
                }
            }
            .transaction { transaction in
                transaction.animation = animation
            }
            .overlay(alignment: .topTrailing) {
                if !shelfState.isEmpty && !isConfirmingClearAll {
                    clearAllButton
                        .padding(8)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .animation(.smooth(duration: 0.2), value: shelfState.isEmpty)
            .onChange(of: shelfState.isEmpty) { _, isEmpty in
                if isEmpty { isConfirmingClearAll = false }
            }
    }

    private var showsClearConfirmation: Bool {
        isConfirmingClearAll && !shelfState.isEmpty
    }

    private var clearAllButton: some View {
        let symbolColor: Color = isHoveringClearAll ? .red : .white.opacity(0.65)
        let fillColor: Color = isHoveringClearAll ? .red.opacity(0.18) : .black.opacity(0.65)
        let borderColor: Color = isHoveringClearAll ? .red.opacity(0.45) : .white.opacity(0.12)

        return Button {
            isHoveringClearAll = false
            withAnimation(.smooth(duration: 0.2)) { isConfirmingClearAll = true }
        } label: {
            Image(systemName: "trash")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(symbolColor)
                .frame(width: 24, height: 24)
                .background(Circle().fill(fillColor))
                .overlay(Circle().strokeBorder(borderColor, lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.smooth(duration: 0.2)) { isHoveringClearAll = hovering }
        }
        .help("Empty shelf")
        .accessibilityLabel("Empty shelf")
    }

    /// Asked inside the notch: a system alert would take the pointer away and
    /// close the panel behind it.
    private func clearConfirmation(quickLookService: QuickLookService) -> some View {
        VStack(spacing: 10) {
            VStack(spacing: 2) {
                Text("Empty the shelf?")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(.white)
                Text("Your original files are not deleted.")
                    .font(.caption)
                    .foregroundStyle(.gray)
            }
            .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                Button("Cancel") {
                    withAnimation(.smooth(duration: 0.2)) { isConfirmingClearAll = false }
                }
                Button("Empty shelf", role: .destructive) {
                    if quickLookService.isQuickLookOpen { quickLookService.hide() }
                    withAnimation(.smooth(duration: 0.2)) {
                        ShelfActionService.removeAll()
                        isConfirmingClearAll = false
                    }
                }
                .tint(.red)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private func content(quickLookService: QuickLookService) -> some View {
        @Bindable var interaction = dropInteraction

        return Group {
            if shelfState.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "tray.and.arrow.down")
                        .symbolVariant(.fill)
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.white, .gray)
                        .imageScale(.large)

                    Text("Drop files here")
                        .foregroundStyle(.gray)
                        .font(.system(.title3, design: .rounded))
                        .fontWeight(.medium)
                }
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: spacing) {
                        ForEach(displayedItems) { item in
                            ShelfItemView(
                                item: item,
                                quickLookService: quickLookService,
                                dropInteraction: dropInteraction
                            )
                        }
                    }
                }
                .padding(-spacing)
                .scrollIndicators(.never)
                .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], isTargeted: $interaction.dragDetectorTargeting) { providers in
                    handleDrop(providers: providers)
                }
            }
        }
        .onAppear {
            shelfState.cleanupInvalidItems()
        }
    }
}

private struct ShelfBackgroundInteractionView: NSViewRepresentable {
    func makeNSView(context: Context) -> BackgroundView {
        BackgroundView()
    }

    func updateNSView(_ nsView: BackgroundView, context: Context) {}

    static func dismantleNSView(_ nsView: BackgroundView, coordinator: ()) {
        nsView.stopMonitoring()
    }

    final class BackgroundView: NSView {
        private var eventMonitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopMonitoring()

            guard window != nil else { return }
            eventMonitor = NSEvent.addLocalMonitorForEvents(
                matching: .leftMouseDown
            ) { [weak self] event in
                self?.handle(event)
                return event
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            nil
        }

        func stopMonitoring() {
            guard let eventMonitor else { return }
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }

        private func handle(_ event: NSEvent) {
            guard let window,
                  event.window === window,
                  bounds.contains(convert(event.locationInWindow, from: nil)),
                  let contentView = window.contentView
            else { return }

            let hitPoint = contentView.convert(event.locationInWindow, from: nil)
            guard !isShelfItemInteraction(contentView.hitTest(hitPoint)) else { return }

            ShelfSelectionModel.shared.clear()
        }

        private func isShelfItemInteraction(_ hitView: NSView?) -> Bool {
            var view = hitView
            while let currentView = view {
                if currentView is any ShelfItemInteractionSurface {
                    return true
                }
                view = currentView.superview
            }
            return false
        }
    }
}

private struct ShelfQuickLookHost<Content: View>: View {
    @State private var service = QuickLookService()
    @ViewBuilder let content: (QuickLookService) -> Content

    var body: some View {
        content(service)
            .quickLookPresenter(using: service)
    }
}
