//
//  HoverButton.swift
//  boringNotch
//
//  Created by Kraigo on 04.09.2024.
//

import SwiftUI

private struct HoverButtonIsSmallKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Where several share a row with something else.
    var hoverButtonIsSmall: Bool {
        get { self[HoverButtonIsSmallKey.self] }
        set { self[HoverButtonIsSmallKey.self] = newValue }
    }
}

struct HoverButton: View {
    var icon: String
    var iconColor: Color = .primary
    var scale: Image.Scale = .medium
    var action: () -> Void
    var contentTransition: ContentTransition = .symbolEffect

    @State private var isHovering = false
    @Environment(\.hoverButtonIsSmall) private var isSmall

    var body: some View {
        let size = CGFloat(scale == .large ? (isSmall ? 32 : 40) : (isSmall ? 28 : 30))

        Button(action: action) {
            Rectangle()
                .fill(.clear)
                .contentShape(Rectangle())
                .frame(width: size, height: size)
                .overlay {
                    Capsule()
                        .fill(isHovering ? Color.gray.opacity(0.2) : .clear)
                        .frame(width: size, height: size)
                        .overlay {
                            Image(systemName: icon)
                                .foregroundColor(iconColor)
                                .contentTransition(contentTransition)
                                .font(isSmall ? .system(size: scale == .large ? 21 : 14) : scale == .large ? .largeTitle : .body)
                        }
                }
        }
        .buttonStyle(PlainButtonStyle())
        .onHover { hovering in
            withAnimation(NotchMotion.change) {
                isHovering = hovering
            }
        }
    }
}
