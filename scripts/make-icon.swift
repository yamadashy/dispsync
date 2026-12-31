#!/usr/bin/env swift
// Rebuilds swift/Resources/icon/AppIcon.icns from the SVGs next to it. Run: swift scripts/make-icon.swift
import AppKit

let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "swift/Resources/icon")
let iconset = FileManager.default.temporaryDirectory.appending(path: "dispsync-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        // The thicker lines stay visible in the smallest images.
        let source = folder.appending(path: pixels <= 32 ? "AppIcon-small.svg" : "AppIcon.svg")
        guard let image = NSImage(contentsOf: source),
              let bitmap = NSBitmapImageRep(
                  bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                  bytesPerRow: 0, bitsPerPixel: 0)?.retagging(with: .sRGB),
              let context = NSGraphicsContext(bitmapImageRep: bitmap)
        else { fatalError("cannot draw \(source.path)") }
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        context.flushGraphics()
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: iconset.appending(path: name))
    }
}

let iconutil = try Process.run(
    URL(filePath: "/usr/bin/iconutil"),
    arguments: ["--convert", "icns", "--output", folder.appending(path: "AppIcon.icns").path, iconset.path])
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed") }
