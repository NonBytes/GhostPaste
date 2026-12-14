import AppKit

let output = CommandLine.arguments[1]
let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                          isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: size, height: size).fill()
let tile = NSBezierPath(roundedRect: NSRect(x: 72, y: 72, width: 880, height: 880), xRadius: 200, yRadius: 200)
NSGradient(starting: NSColor(srgbRed: 0.05, green: 0.55, blue: 1, alpha: 1),
           ending: NSColor(srgbRed: 0.13, green: 0.26, blue: 0.78, alpha: 1))!.draw(in: tile, angle: -70)
// Lens ring with a short handle, containing two redaction bars.
let handle = NSBezierPath()
handle.move(to: NSPoint(x: 640, y: 370))
handle.line(to: NSPoint(x: 770, y: 240))
handle.lineWidth = 88
handle.lineCapStyle = .round
NSColor.white.setStroke()
handle.stroke()
let lens = NSBezierPath(ovalIn: NSRect(x: 235, y: 335, width: 480, height: 480))
lens.lineWidth = 62
NSColor.white.setStroke()
lens.stroke()
NSColor.white.setFill()
NSBezierPath(roundedRect: NSRect(x: 330, y: 595, width: 290, height: 52), xRadius: 16, yRadius: 16).fill()
NSBezierPath(roundedRect: NSRect(x: 330, y: 505, width: 180, height: 52), xRadius: 16, yRadius: 16).fill()
for x in [540, 590] {
    NSBezierPath(ovalIn: NSRect(x: x, y: 517, width: 28, height: 28)).fill()
}
NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
