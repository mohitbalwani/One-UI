// Draws the One UI app icon and writes AppIcon.icns into the folder given as the first argument.
import AppKit

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let iconset = NSTemporaryDirectory() + "OneUI.iconset"
try? FileManager.default.removeItem(atPath: iconset)
try FileManager.default.createDirectory(atPath: iconset, withIntermediateDirectories: true)

func render(_ pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let size = CGFloat(pixels)
    let inset = size * 0.1
    let tile = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let shape = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
    NSGradient(colors: [
        NSColor(red: 0.16, green: 0.17, blue: 0.22, alpha: 1),
        NSColor(red: 0.07, green: 0.08, blue: 0.11, alpha: 1),
    ])!.draw(in: shape, angle: -90)

    // Three stacked session rows; the top one is the live one.
    let colors = [
        NSColor(red: 0.30, green: 0.85, blue: 0.55, alpha: 1),
        NSColor(white: 1, alpha: 0.55),
        NSColor(white: 1, alpha: 0.28),
    ]
    let rowHeight = tile.height * 0.13
    let gap = tile.height * 0.085
    let width = tile.width * 0.56
    let top = tile.midY + rowHeight * 1.5 + gap
    for (index, color) in colors.enumerated() {
        let y = top - CGFloat(index + 1) * rowHeight - CGFloat(index) * gap
        let row = NSRect(x: tile.midX - width / 2, y: y, width: width, height: rowHeight)
        color.setFill()
        NSBezierPath(roundedRect: row, xRadius: rowHeight / 2, yRadius: rowHeight / 2).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
    try render(points * scale).write(to: URL(fileURLWithPath: iconset + "/" + name))
}

let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconset, "-o", output + "/AppIcon.icns"]
try task.run()
task.waitUntilExit()
