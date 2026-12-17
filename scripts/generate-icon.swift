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

// Stealth indigo squircle tile
let tile = NSBezierPath(roundedRect: NSRect(x: 72, y: 72, width: 880, height: 880), xRadius: 200, yRadius: 200)
NSGradient(
    starting: NSColor(srgbRed: 0.36, green: 0.31, blue: 0.96, alpha: 1),
    ending: NSColor(srgbRed: 0.11, green: 0.09, blue: 0.31, alpha: 1)
)!.draw(in: tile, angle: -65)

// Minimalist ghost silhouette
let ghost = NSBezierPath()
ghost.move(to: NSPoint(x: 272, y: 245))
ghost.line(to: NSPoint(x: 272, y: 540))
ghost.curve(to: NSPoint(x: 512, y: 790), controlPoint1: NSPoint(x: 272, y: 695), controlPoint2: NSPoint(x: 375, y: 790))
ghost.curve(to: NSPoint(x: 752, y: 540), controlPoint1: NSPoint(x: 649, y: 790), controlPoint2: NSPoint(x: 752, y: 695))
ghost.line(to: NSPoint(x: 752, y: 245))
// 3 smooth scalloped waves at the bottom (AppKit origin at bottom-left)
ghost.curve(to: NSPoint(x: 672, y: 292), controlPoint1: NSPoint(x: 730, y: 245), controlPoint2: NSPoint(x: 700, y: 292))
ghost.curve(to: NSPoint(x: 592, y: 245), controlPoint1: NSPoint(x: 644, y: 292), controlPoint2: NSPoint(x: 616, y: 245))
ghost.curve(to: NSPoint(x: 512, y: 292), controlPoint1: NSPoint(x: 568, y: 245), controlPoint2: NSPoint(x: 538, y: 292))
ghost.curve(to: NSPoint(x: 432, y: 245), controlPoint1: NSPoint(x: 486, y: 292), controlPoint2: NSPoint(x: 456, y: 245))
ghost.curve(to: NSPoint(x: 352, y: 292), controlPoint1: NSPoint(x: 408, y: 245), controlPoint2: NSPoint(x: 378, y: 292))
ghost.curve(to: NSPoint(x: 272, y: 245), controlPoint1: NSPoint(x: 326, y: 292), controlPoint2: NSPoint(x: 294, y: 245))
ghost.close()
NSColor.white.setFill()
ghost.fill()

// Redaction censor bar across the eyes
NSColor(srgbRed: 0.13, green: 0.11, blue: 0.36, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 342, y: 525, width: 340, height: 84), xRadius: 24, yRadius: 24).fill()

// Subtle masked text dashes inside the censor bar
NSColor(srgbRed: 0.78, green: 0.80, blue: 1.0, alpha: 0.92).setFill()
NSBezierPath(roundedRect: NSRect(x: 376, y: 557, width: 120, height: 20), xRadius: 10, yRadius: 10).fill()
NSBezierPath(roundedRect: NSRect(x: 516, y: 557, width: 68, height: 20), xRadius: 10, yRadius: 10).fill()
NSBezierPath(ovalIn: NSRect(x: 604, y: 557, width: 20, height: 20)).fill()
NSBezierPath(ovalIn: NSRect(x: 636, y: 557, width: 20, height: 20)).fill()

NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
