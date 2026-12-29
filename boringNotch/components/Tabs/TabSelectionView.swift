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
func visibleTabs(agentsEnabled: Bool, shelfEnabled: Bool, statsEnabled: Bool) -> [TabModel] {
    var result = [TabModel(label: "Home", icon: "house.fill", view: .home)]
    if agentsEnabled {
        result.append(TabModel(label: "Agents", icon: "sparkles", view: .agents))
    }
    if shelfEnabled {
        result.append(TabModel(label: "Shelf", icon: "tray.fill", view: .shelf))
    }
    if statsEnabled {
        result.append(TabModel(label: "Stats", icon: "cpu", view: .stats))
    }
    return result
}

/// Keeps the tabs beside the hardware's notch, which would hide whatever ran
/// under it: only the selected one is labeled, and not even that one when
/// there is no room.
struct TabBarLayout: Equatable {
    static let labeledWidth: CGFloat = 88
    static let minimumLabeledWidth: CGFloat = 72
    static let iconWidth: CGFloat = 34
    /// Between the last tab and the notch.
    static let notchMargin: CGFloat = 4

    let iconWidth: CGFloat
    let selectedWidth: CGFloat
    let showsLabel: Bool
    let totalWidth: CGFloat

    init(tabCount: Int, closedNotchWidth: CGFloat, contentWidth: CGFloat = openNotchContentWidth) {
        let count = CGFloat(max(tabCount, 1))
        let available = max(0, (contentWidth - closedNotchWidth) / 2 - Self.notchMargin)
        let left = available - (count - 1) * Self.iconWidth
        showsLabel = left >= Self.minimumLabeledWidth
        iconWidth = showsLabel ? Self.iconWidth : min(Self.iconWidth, available / count)
        selectedWidth = showsLabel ? min(left, Self.labeledWidth) : iconWidth
        totalWidth = (count - 1) * iconWidth + selectedWidth
    }
}

struct TabSelectionView: View {
    @EnvironmentObject private var vm: BoringViewModel
    @ObservedObject var coordinator = BoringViewCoordinator.shared
    @Default(.agentActivityFeedEnabled) private var agentsEnabled
    @Default(.boringShelf) private var shelfEnabled
    @Default(.systemStatsEnabled) private var statsEnabled
    @Namespace var animation

    var body: some View {
        let tabs = visibleTabs(agentsEnabled: agentsEnabled, shelfEnabled: shelfEnabled, statsEnabled: statsEnabled)
        let layout = TabBarLayout(tabCount: tabs.count, closedNotchWidth: vm.closedNotchSize.width)
        HStack(spacing: 0) {
            ForEach(tabs) { tab in
                let isSelected = tab.view == coordinator.currentView
                TabButton(label: tab.label, icon: tab.icon, selected: isSelected, showsLabel: isSelected && layout.showsLabel) {
                    withAnimation(.smooth) {
                        coordinator.currentView = tab.view
                    }
                }
                .frame(width: isSelected ? layout.selectedWidth : layout.iconWidth, height: 26)
                .foregroundStyle(isSelected ? .white : Color(white: 0.65))
                .background {
                    if isSelected {
                        Capsule()
                            .fill(Color(nsColor: .secondarySystemFill))
                            .matchedGeometryEffect(id: "capsule", in: animation)
                    }
                }
            }
        }
        .clipShape(Capsule())
    }
}

#Preview {
    BoringHeader().environmentObject(BoringViewModel(camera: CameraModel()))
}
