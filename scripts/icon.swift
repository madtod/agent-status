import AppKit
// Draws the app icon: a small status list with one row per state.
// swiftc -o build/icon scripts/icon.swift && build/icon build/AppIcon.iconset && iconutil -c icns -o Resources/AppIcon.icns build/AppIcon.iconset
let out = CommandLine.arguments[1]
func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let u = CGFloat(pixels) / 1024
    NSColor(red: 0.13, green: 0.14, blue: 0.17, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u), xRadius: 185 * u, yRadius: 185 * u).fill()
    let rows: [(NSColor, CGFloat, CGFloat)] = [(.init(red: 1, green: 0.62, blue: 0.2, alpha: 1), 676, 330), (.init(red: 0.25, green: 0.56, blue: 1, alpha: 1), 512, 400), (.init(red: 0.3, green: 0.8, blue: 0.42, alpha: 1), 348, 270)]
    for (color, y, width) in rows {
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: 232 * u, y: (y - 52) * u, width: 104 * u, height: 104 * u)).fill()
        NSColor(white: 0.93, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 392 * u, y: (y - 30) * u, width: width * u, height: 60 * u), xRadius: 30 * u, yRadius: 30 * u).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try! draw(size).write(to: URL(fileURLWithPath: "\(out)/icon_\(size)x\(size).png"))
    try! draw(size * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(size)x\(size)@2x.png"))
}
