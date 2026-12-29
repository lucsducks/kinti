//
//  TabButton.swift
//  boringNotch
//
//  Created by Hugo Persson on 2024-08-24.
//

import SwiftUI

struct TabButton: View {
    enum Content {
        case label, symbol, symbolAndLabel
    }

    let label: String
    let icon: String
    let selected: Bool
    var content = Content.symbol
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            HStack(spacing: 5) {
                if content != .label {
                    Image(systemName: icon)
                        .font(.system(size: 12.5, weight: .medium))
                }
                if content != .symbol {
                    Text(LocalizedStringKey(label))
                        .font(.system(size: TabBarLayout.fontSize, weight: selected ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .padding(.horizontal, content == .label ? 0 : 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Capsule())
        }
        .buttonStyle(PlainButtonStyle())
        .help(LocalizedStringKey(label))
        .accessibilityLabel(LocalizedStringKey(label))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#Preview {
    TabButton(label: "Home", icon: "tray.fill", selected: true) {
        Log.general.debug("Tapped")
    }
}
