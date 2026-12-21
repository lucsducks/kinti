// make-icon.swift — turns a full-bleed square PNG into Kinti's app icon.
// SPDX-License-Identifier: GPL-3.0-only
//
//   swift Configuration/make-icon.swift <art.png> [output.png]
//
// Without an output path it rewrites the AppIcon and logo2 assets. With one it
// only writes a 1024 px preview. Applies the macOS icon grid: an 824 px rounded
// tile centred on a 1024 px transparent canvas.

import AppKit

let arguments = CommandLine.arguments
guard arguments.count >= 2, let source = NSImage(contentsOfFile: arguments[1]),
      let art = source.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    FileHandle.standardError.write(Data("usage: make-icon.swift <art.png> [output.png]\n".utf8))
    exit(1)
}

func render(_ size: Int) -> Data {
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.interpolationQuality = .high
    let unit = CGFloat(size) / 1024
    let tile = CGRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit)
    context.addPath(CGPath(roundedRect: tile, cornerWidth: 185 * unit, cornerHeight: 185 * unit, transform: nil))
    context.clip()
    context.draw(art, in: tile)
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

if arguments.count > 2 {
    try render(1024).write(to: URL(fileURLWithPath: arguments[2]))
    exit(0)
}

let assets = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("boringNotch/Assets.xcassets")
let icons = assets.appendingPathComponent("AppIcon.appiconset")
var entries: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "kinti-\(points)@\(scale)x.png"
        try render(points * scale).write(to: icons.appendingPathComponent(name))
        entries.append(["filename": name, "idiom": "mac", "scale": "\(scale)x", "size": "\(points)x\(points)"])
    }
}
let info: [String: Any] = ["author": "xcode", "version": 1]
func writeContents(_ images: [[String: String]], to folder: URL) throws {
    let data = try JSONSerialization.data(
        withJSONObject: ["images": images, "info": info], options: [.prettyPrinted, .sortedKeys])
    try data.write(to: folder.appendingPathComponent("Contents.json"))
}
try writeContents(entries, to: icons)
let logo = assets.appendingPathComponent("logo2.imageset")
try render(1024).write(to: logo.appendingPathComponent("kinti.png"))
try writeContents([["filename": "kinti.png", "idiom": "universal"]], to: logo)
