//
//  ShelfView.swift
//  boringNotch
//
//  Created by Alexander on 2025-09-24.
//

import SwiftUI
import AppKit
import Defaults

struct ShelfView: View {
    /// Of a thumbnail, and of the place to share.
    static let tileSize = CGSize(width: 104, height: 68)
    static let spacing: CGFloat = 16

    @EnvironmentObject private var vm: BoringViewModel
    let dropInteraction: DropInteractionState
    @StateObject var shelfState = ShelfStateViewModel.shared
    @ObservedObject private var coordinator = BoringViewCoordinator.shared

    private var displayedItems: [ShelfItem] {
        Defaults[.reverseShelfOrdering] ? Array(shelfState.items.reversed()) : shelfState.items
    }

    private var isConfirming: Bool { coordinator.showsWholeSection && !shelfState.isEmpty }

    var body: some View {
        @Bindable var interaction = dropInteraction

        ShelfQuickLookHost { quickLookService in
            if isConfirming {
                clearConfirmation(quickLookService: quickLookService)
            } else {
                HStack(alignment: .top, spacing: Self.spacing) {
                    items(quickLookService: quickLookService)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .overlay { dropOutline }
                        .contentShape(Rectangle())
                        .onDrop(of: [.fileURL, .url, .utf8PlainText, .plainText, .data], isTargeted: $interaction.dragDetectorTargeting) { providers in
                            handleDrop(providers: providers)
                        }
                    FileShareView(dropInteraction: dropInteraction)
                        .padding(.top, 14)
                }
            }
        }
        .onAppear { shelfState.cleanupInvalidItems() }
        .onChange(of: shelfState.isEmpty) { _, isEmpty in
            if isEmpty { coordinator.showsWholeSection = false }
        }
        .onDisappear { vm.isHoveringCalendar = false }
    }

    /// Only while something is being dragged.
    @ViewBuilder
    private var dropOutline: some View {
        if dropInteraction.anyDropZoneTargeting {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(
                    .white.opacity(dropInteraction.dragDetectorTargeting ? 0.8 : 0.35),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [7, 6])
                )
                .padding(.vertical, 6)
                .allowsHitTesting(false)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard !ShelfSelectionModel.shared.isDragging else { return false }
        dropInteraction.dropEvent = true
        shelfState.load(providers)
        return true
    }

    @ViewBuilder
    private func items(quickLookService: QuickLookService) -> some View {
        if shelfState.isEmpty {
            VStack(spacing: 3) {
                Text("Drop files here")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                Text("They stay until you take them out")
                    .font(.system(size: 12))
                    .foregroundStyle(AgentStyle.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .combine)
        } else {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Self.spacing) {
                    ForEach(displayedItems) { item in
                        ShelfItemView(item: item, quickLookService: quickLookService, dropInteraction: dropInteraction)
                    }
                }
                .padding(.top, 14)
            }
            .scrollIndicators(.never)
            .background { ShelfBackgroundInteractionView() }
            .onHover { vm.isHoveringCalendar = $0 }
        }
    }

    /// Asked inside the notch: a system alert would take the pointer away and
    /// close the panel behind it.
    private func clearConfirmation(quickLookService: QuickLookService) -> some View {
        VStack(spacing: 14) {
            VStack(spacing: 3) {
                Text("Empty the shelf?")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Your original files are not deleted.")
                    .font(.system(size: 12))
                    .foregroundStyle(AgentStyle.secondaryText)
            }
            .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                Button("Cancel") {
                    withAnimation(NotchMotion.quick) { coordinator.showsWholeSection = false }
                }
                .buttonStyle(NotchButtonStyle())
                Button("Empty shelf", role: .destructive) {
                    if quickLookService.isQuickLookOpen { quickLookService.hide() }
                    withAnimation(NotchMotion.quick) {
                        ShelfActionService.removeAll()
                        coordinator.showsWholeSection = false
                    }
                }
                .buttonStyle(NotchButtonStyle(isProminent: true))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
