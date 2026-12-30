//
//  ShelfItemView.swift
//  boringNotch
//
//  Created by Alexander on 2025-09-24.
//

import SwiftUI

struct ShelfItemView: View {
    let item: ShelfItem
    let quickLookService: QuickLookService
    let dropInteraction: DropInteractionState
    @StateObject private var viewModel: ShelfItemViewModel
    @State private var selectionState: ShelfItemSelectionState
    @State private var debouncedDropTarget = false

    private var isSelected: Bool { selectionState.isSelected }

    init(
        item: ShelfItem,
        quickLookService: QuickLookService,
        dropInteraction: DropInteractionState
    ) {
        self.item = item
        self.quickLookService = quickLookService
        self.dropInteraction = dropInteraction
        _viewModel = StateObject(wrappedValue: ShelfItemViewModel(item: item))
        _selectionState = State(initialValue: ShelfSelectionModel.shared.state(for: item.id))
    }

    var body: some View {
        itemContent
        .onChange(of: viewModel.isDropTargeted) { _, targeted in
            dropInteraction.dragDetectorTargeting = targeted
        }
        .task(id: viewModel.isDropTargeted) {
            let targeted = viewModel.isDropTargeted
            do {
                try await Task.sleep(for: .milliseconds(50))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            debouncedDropTarget = targeted
        }
        .task(id: item.id) {
            await viewModel.loadThumbnail()
        }
        .onAppear {
            viewModel.onQuickLookRequest = { urls in
                quickLookService.show(urls: urls, selectFirst: true)
            }
        }
    }

    // MARK: - View Components

    private var itemContent: some View {
        VStack(spacing: 6) {
            thumbnail
            Text(item.displayName)
                .font(.system(size: 12))
                .foregroundStyle(isSelected ? .white : AgentStyle.secondaryText)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(width: ShelfView.tileSize.width)
        .contentShape(Rectangle())
        .animation(.easeInOut(duration: 0.1), value: debouncedDropTarget)
        .animation(.easeInOut(duration: 0.1), value: isSelected)
        .help(Text(verbatim: item.displayName))
        .overlay {
            ShelfItemInteractionView(
                item: item,
                viewModel: viewModel,
                dragPreview: {
                    DragPreviewView(
                        thumbnail: viewModel.thumbnail ?? item.icon,
                        displayName: item.displayName
                    )
                },
                onPrimaryClick: viewModel.handleClick,
                onContextClick: viewModel.handleRightClick
            )
        }
    }

    /// What is in the file, or its icon.
    private var thumbnail: some View {
        ZStack {
            Color.white.opacity(debouncedDropTarget ? 0.2 : 0.08)
            if let image = viewModel.thumbnail {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: ShelfView.tileSize.width, height: ShelfView.tileSize.height, alignment: .top)
            } else {
                Image(nsImage: item.icon)
                    .resizable().scaledToFit()
                    .frame(width: 44, height: 44)
            }
        }
        .frame(width: ShelfView.tileSize.width, height: ShelfView.tileSize.height)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(.white.opacity(isSelected || debouncedDropTarget ? 0.9 : 0), lineWidth: 2)
        }
    }
}
