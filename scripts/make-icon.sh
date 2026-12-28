#!/bin/bash
# Turns assets/icon.svg into assets/icon.icns. Only needed after changing the drawing.
set -euo pipefail
cd "$(dirname "$0")/../assets"
set="$(mktemp -d)/icon.iconset"
mkdir "$set"
cat > "$set/../draw.swift" <<'SWIFT'
import AppKit
let source = NSImage(contentsOfFile: CommandLine.arguments[1])!
for (name, pixels) in [16, 32, 128, 256, 512].flatMap({ [("\($0)x\($0)", $0), ("\($0)x\($0)@2x", $0 * 2)] }) {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    source.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    try! bitmap.representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: "\(CommandLine.arguments[2])/icon_\(name).png"))
}
SWIFT
swift "$set/../draw.swift" icon.svg "$set"
iconutil --convert icns "$set" --output icon.icns
