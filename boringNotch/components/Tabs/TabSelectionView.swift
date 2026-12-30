//
//  TabSelectionView.swift
//  boringNotch
//
//  Created by Hugo Persson on 2024-08-25.
//

import Defaults
import SwiftUI

struct TabModel: Identifiable {
    // Keyed by view so a tab keeps its identity when the list is rebuilt.
    var id: NotchViews { view }
    let label: String
    let icon: String
    let view: NotchViews
}

/// Tabs shown in the notch header. Optional tabs only appear while their
/// feature is enabled in Settings.
func visibleTabs(agentsEnabled: Bool, shelfEnabled: Bool, notesEnabled: Bool, statsEnabled: Bool) -> [TabModel] {
    var result = [TabModel(label: "Home", icon: "house.fill", view: .home)]
    if agentsEnabled {
        result.append(TabModel(label: "Agents", icon: "sparkles", view: .agents))
    }
    if shelfEnabled {
        result.append(TabModel(label: "Shelf", icon: "tray.fill", view: .shelf))
    }
    if notesEnabled {
        result.append(TabModel(label: "Notes", icon: "note.text", view: .notes))
    }
    if statsEnabled {
        result.append(TabModel(label: "Stats", icon: "cpu", view: .stats))
    }
    return result
}

/// Keeps the tabs beside the hardware's notch, which would hide whatever ran
/// under it. Up to four are words; with more, or in a language with longer
/// ones, they are symbols and only the selected one is labeled.
struct TabBarLayout: Equatable {
    enum Style: Equatable {
        case words
        case symbolsWithLabel
        case symbols
    }

    static let fontSize: CGFloat = 11
    static let wordPadding: CGFloat = 4.5
    static let maximumWords = 4
    static let labeledWidth: CGFloat = 88
    static let minimumLabeledWidth: CGFloat = 66
    static let iconWidth: CGFloat = 30
    /// Between the last tab and the notch.
    static let notchMargin: CGFloat = 5

    let style: Style
    /// Of each tab while it is not selected.
    let widths: [CGFloat]
    let selectedWidth: CGFloat?
    let totalWidth: CGFloat

    /// - Parameter labelWidths: How wide each label is when selected, which is
    ///   its widest. The tabs keep these widths, so they never move.
    init(labelWidths: [CGFloat], closedNotchWidth: CGFloat, contentWidth: CGFloat = NotchSizing.headerContentWidth) {
        let count = CGFloat(max(labelWidths.count, 1))
        let available = max(0, (contentWidth - closedNotchWidth) / 2 - Self.notchMargin)
        let words = labelWidths.map { $0.rounded(.up) + 2 * Self.wordPadding }
        let wordsWidth = words.reduce(0, +)
        if labelWidths.count <= Self.maximumWords, wordsWidth <= available {
            style = .words
            widths = words
            selectedWidth = nil
            totalWidth = wordsWidth
            return
        }
        let left = available - (count - 1) * Self.iconWidth
        if left >= Self.minimumLabeledWidth {
            style = .symbolsWithLabel
            widths = labelWidths.map { _ in Self.iconWidth }
            let selected = min(left, Self.labeledWidth)
            selectedWidth = selected
            totalWidth = (count - 1) * Self.iconWidth + selected
        } else {
            style = .symbols
            let width = min(Self.iconWidth, available / count)
            widths = labelWidths.map { _ in width }
            selectedWidth = nil
            totalWidth = count * width
        }
    }

    func width(at index: Int, isSelected: Bool) -> CGFloat {
        isSelected ? selectedWidth ?? widths[index] : widths[index]
    }

    @MainActor private static var measured: [String: CGFloat] = [:]

    /// Remembered, for the tabs ask every time they are drawn.
    @MainActor static func labelWidth(_ label: String) -> CGFloat {
        if let known = measured[label] { return known }
        let width = measure(label)
        measured[label] = width
        return width
    }

    private static func measure(_ label: String) -> CGFloat {
        let text = Bundle.main.localizedString(forKey: label, value: label, table: nil)
        return (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: fontSize, weight: .semibold)]).width
    }
}

struct TabSelectionView: View {
    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @Default(.agentActivityFeedEnabled) private var agentsEnabled
    @Default(.boringShelf) private var shelfEnabled
    @Default(.quickNotesEnabled) private var notesEnabled
    @Default(.systemStatsEnabled) private var statsEnabled
    @Namespace var animation

    var body: some View {
        let tabs = visibleTabs(
            agentsEnabled: agentsEnabled, shelfEnabled: shelfEnabled, notesEnabled: notesEnabled, statsEnabled: statsEnabled
        )
        let layout = TabBarLayout(
            labelWidths: tabs.map { TabBarLayout.labelWidth($0.label) }, closedNotchWidth: vm.closedNotchSize.width
        )
        HStack(spacing: 0) {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                let isSelected = tab.view == coordinator.currentView
                TabButton(label: tab.label, icon: tab.icon, selected: isSelected, content: content(layout.style, isSelected: isSelected)) {
                    withAnimation(NotchMotion.change) {
                        coordinator.currentView = tab.view
                    }
                }
                .frame(width: layout.width(at: index, isSelected: isSelected), height: 24)
                .foregroundStyle(isSelected ? .white : Color(white: 0.65))
                // Only the capsule moves. Blending the old label into the new one
                // would draw every letter again for every frame.
                .contentTransition(.identity)
                .animation(nil, value: isSelected)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(.white.opacity(0.16))
                            .matchedGeometryEffect(id: "capsule", in: animation)
                    }
                }
            }
        }
    }

    private func content(_ style: TabBarLayout.Style, isSelected: Bool) -> TabButton.Content {
        switch style {
        case .words: .label
        case .symbolsWithLabel: isSelected ? .symbolAndLabel : .symbol
        case .symbols: .symbol
        }
    }
}

#Preview {
    BoringHeader().environmentObject(BoringViewModel(camera: CameraModel()))
}
