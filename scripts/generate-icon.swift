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
let shield = NSBezierPath()
shield.move(to: NSPoint(x: 512, y: 812))
shield.line(to: NSPoint(x: 752, y: 720))
shield.line(to: NSPoint(x: 752, y: 510))
shield.curve(to: NSPoint(x: 512, y: 238), controlPoint1: NSPoint(x: 752, y: 365), controlPoint2: NSPoint(x: 628, y: 282))
shield.curve(to: NSPoint(x: 272, y: 510), controlPoint1: NSPoint(x: 396, y: 282), controlPoint2: NSPoint(x: 272, y: 365))
shield.line(to: NSPoint(x: 272, y: 720))
shield.close()
NSColor.white.setFill()
shield.fill()
NSColor(srgbRed: 0.10, green: 0.39, blue: 0.88, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 356, y: 570, width: 312, height: 60), xRadius: 20, yRadius: 20).fill()
NSBezierPath(roundedRect: NSRect(x: 356, y: 470, width: 200, height: 60), xRadius: 20, yRadius: 20).fill()
for x in [590, 636] { NSBezierPath(ovalIn: NSRect(x: x, y: 485, width: 30, height: 30)).fill() }
NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
