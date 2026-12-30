//
//  NSImage+Contour.swift
//  boringNotch
//
//  SPDX-License-Identifier: GPL-3.0-only
//

import AppKit

extension NSImage {
    /// The strongest color of the left and of the right half, light enough to
    /// be seen on black. White for a cover without any.
    func contourColors() async -> [NSColor] {
        guard let image = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [.white] }
        return await Task.detached(priority: .utility) { Self.contourColors(of: image) }.value
    }

    nonisolated static func contourColors(of image: CGImage) -> [NSColor] {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard isDrawn else { return [.white] }

        func color(from: Int, to: Int) -> NSColor? {
            var red = 0.0, green = 0.0, blue = 0.0, weight = 0.0
            for y in 0..<side {
                for x in from..<to {
                    let i = (y * side + x) * 4
                    let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
                    let high = max(r, g, b), low = min(r, g, b)
                    // How much color there is in it, so that greys do not wash it out.
                    let w = pow(high - low, 2) * high
                    red += r * w; green += g * w; blue += b * w; weight += w
                }
            }
            guard weight / Double(side * (to - from)) > 0.004 else { return nil }
            let mixed = NSColor(srgbRed: red / weight, green: green / weight, blue: blue / weight, alpha: 1)
            return NSColor(
                colorSpace: .sRGB, hue: mixed.hueComponent, saturation: min(mixed.saturationComponent, 0.7),
                brightness: max(mixed.brightnessComponent, 0.92), alpha: 1
            )
        }
        let colors = [color(from: 0, to: side / 2), color(from: side / 2, to: side)].compactMap { $0 }
        return colors.isEmpty ? [.white] : colors
    }
}
