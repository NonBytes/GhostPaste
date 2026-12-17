import AppKit

let output = CommandLine.arguments[1]
let size = 1024

let cg = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)

NSColor.clear.setFill()
NSRect(x: 0, y: 0, width: size, height: size).fill()

// 1. Deep obsidian-indigo squircle tile
let tileRect = NSRect(x: 72, y: 72, width: 880, height: 880)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 205, yRadius: 205)

NSGraphicsContext.saveGraphicsState()
tile.addClip()

NSGradient(
    starting: NSColor(srgbRed: 0.165, green: 0.122, blue: 0.480, alpha: 1),
    ending: NSColor(srgbRed: 0.031, green: 0.024, blue: 0.086, alpha: 1)
)!.draw(in: tileRect, angle: -52)

// Intense electric-indigo backlight behind phantom
let backlight = NSGradient(
    colors: [
        NSColor(srgbRed: 0.46, green: 0.38, blue: 1.0, alpha: 0.46),
        NSColor(srgbRed: 0.34, green: 0.25, blue: 0.94, alpha: 0.16),
        NSColor(srgbRed: 0.08, green: 0.06, blue: 0.24, alpha: 0.0)
    ]
)!
backlight.draw(
    fromCenter: NSPoint(x: 512, y: 545),
    radius: 0,
    toCenter: NSPoint(x: 512, y: 545),
    radius: 410,
    options: []
)

// Inner rim highlight on tile
NSColor(srgbRed: 0.56, green: 0.49, blue: 1.0, alpha: 0.34).setStroke()
tile.lineWidth = 4
tile.stroke()
NSGraphicsContext.restoreGraphicsState()

// 2. Sleek hooded phantom silhouette (fluid gothic arch + curved wisp tails)
let phantom = NSBezierPath()
phantom.move(to: NSPoint(x: 512, y: 822))
phantom.curve(
    to: NSPoint(x: 282, y: 585),
    controlPoint1: NSPoint(x: 410, y: 812),
    controlPoint2: NSPoint(x: 292, y: 710)
)
phantom.curve(
    to: NSPoint(x: 294, y: 235),
    controlPoint1: NSPoint(x: 278, y: 440),
    controlPoint2: NSPoint(x: 284, y: 310)
)
// 3 fluid tapered wisp tails
phantom.curve(
    to: NSPoint(x: 376, y: 298),
    controlPoint1: NSPoint(x: 320, y: 240),
    controlPoint2: NSPoint(x: 348, y: 298)
)
phantom.curve(
    to: NSPoint(x: 512, y: 206),
    controlPoint1: NSPoint(x: 412, y: 298),
    controlPoint2: NSPoint(x: 458, y: 206)
)
phantom.curve(
    to: NSPoint(x: 648, y: 298),
    controlPoint1: NSPoint(x: 566, y: 206),
    controlPoint2: NSPoint(x: 612, y: 298)
)
phantom.curve(
    to: NSPoint(x: 730, y: 235),
    controlPoint1: NSPoint(x: 676, y: 298),
    controlPoint2: NSPoint(x: 704, y: 240)
)
phantom.curve(
    to: NSPoint(x: 742, y: 585),
    controlPoint1: NSPoint(x: 740, y: 310),
    controlPoint2: NSPoint(x: 746, y: 440)
)
phantom.curve(
    to: NSPoint(x: 512, y: 822),
    controlPoint1: NSPoint(x: 732, y: 710),
    controlPoint2: NSPoint(x: 614, y: 812)
)
phantom.close()

// Phantom drop shadow
NSGraphicsContext.saveGraphicsState()
let phantomShadow = NSShadow()
phantomShadow.shadowColor = NSColor(srgbRed: 0.02, green: 0.01, blue: 0.08, alpha: 0.78)
phantomShadow.shadowBlurRadius = 38
phantomShadow.shadowOffset = NSSize(width: 0, height: -18)
phantomShadow.set()
NSColor.black.setFill()
phantom.fill()
NSGraphicsContext.restoreGraphicsState()

// Phantom metallic platinum-to-indigo cloak gradient
NSGraphicsContext.saveGraphicsState()
phantom.addClip()
NSGradient(
    colors: [
        NSColor(srgbRed: 0.99, green: 0.99, blue: 1.0, alpha: 1),
        NSColor(srgbRed: 0.83, green: 0.80, blue: 0.97, alpha: 1),
        NSColor(srgbRed: 0.42, green: 0.37, blue: 0.73, alpha: 1)
    ]
)!.draw(in: phantom.bounds, angle: -90)

// Sharp inner cloak edge highlight
NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.82).setStroke()
phantom.lineWidth = 4
phantom.stroke()
NSGraphicsContext.restoreGraphicsState()

// Smooth curved dark recessed hood void
let hoodVoid = NSBezierPath()
hoodVoid.move(to: NSPoint(x: 512, y: 754))
hoodVoid.curve(
    to: NSPoint(x: 344, y: 565),
    controlPoint1: NSPoint(x: 425, y: 735),
    controlPoint2: NSPoint(x: 346, y: 655)
)
hoodVoid.curve(
    to: NSPoint(x: 512, y: 405),
    controlPoint1: NSPoint(x: 342, y: 470),
    controlPoint2: NSPoint(x: 432, y: 412)
)
hoodVoid.curve(
    to: NSPoint(x: 680, y: 565),
    controlPoint1: NSPoint(x: 592, y: 412),
    controlPoint2: NSPoint(x: 682, y: 470)
)
hoodVoid.curve(
    to: NSPoint(x: 512, y: 754),
    controlPoint1: NSPoint(x: 678, y: 655),
    controlPoint2: NSPoint(x: 599, y: 735)
)
hoodVoid.close()

NSGraphicsContext.saveGraphicsState()
hoodVoid.addClip()
NSGradient(
    starting: NSColor(srgbRed: 0.035, green: 0.025, blue: 0.105, alpha: 1),
    ending: NSColor(srgbRed: 0.110, green: 0.085, blue: 0.265, alpha: 1)
)!.draw(in: hoodVoid.bounds, angle: -90)
NSGraphicsContext.restoreGraphicsState()

// 3. Overhanging sleek obsidian censor visor (smooth rounded-edge bar)
let visorRect = NSRect(x: 230, y: 494, width: 564, height: 94)
let visor = NSBezierPath(roundedRect: visorRect, xRadius: 24, yRadius: 24)

// Visor drop shadow
NSGraphicsContext.saveGraphicsState()
let visorShadow = NSShadow()
visorShadow.shadowColor = NSColor(srgbRed: 0.01, green: 0.01, blue: 0.05, alpha: 0.82)
visorShadow.shadowBlurRadius = 26
visorShadow.shadowOffset = NSSize(width: 0, height: -14)
visorShadow.set()
NSColor(srgbRed: 0.04, green: 0.03, blue: 0.10, alpha: 1).setFill()
visor.fill()
NSGraphicsContext.restoreGraphicsState()

// Visor obsidian gradient + neon-indigo bevel
NSGraphicsContext.saveGraphicsState()
visor.addClip()
NSGradient(
    starting: NSColor(srgbRed: 0.145, green: 0.118, blue: 0.310, alpha: 1),
    ending: NSColor(srgbRed: 0.027, green: 0.020, blue: 0.071, alpha: 1)
)!.draw(in: visorRect, angle: -90)
NSColor(srgbRed: 0.62, green: 0.57, blue: 1.0, alpha: 0.80).setStroke()
visor.lineWidth = 4.5
visor.stroke()
NSGraphicsContext.restoreGraphicsState()

// 4. Fierce slanted glowing eye-slits
let leftEye = NSBezierPath()
leftEye.move(to: NSPoint(x: 338, y: 561))
leftEye.curve(
    to: NSPoint(x: 472, y: 536),
    controlPoint1: NSPoint(x: 385, y: 554),
    controlPoint2: NSPoint(x: 435, y: 544)
)
leftEye.line(to: NSPoint(x: 462, y: 515))
leftEye.curve(
    to: NSPoint(x: 356, y: 527),
    controlPoint1: NSPoint(x: 424, y: 519),
    controlPoint2: NSPoint(x: 386, y: 523)
)
leftEye.close()

let rightEye = NSBezierPath()
rightEye.move(to: NSPoint(x: 686, y: 561))
rightEye.curve(
    to: NSPoint(x: 552, y: 536),
    controlPoint1: NSPoint(x: 639, y: 554),
    controlPoint2: NSPoint(x: 589, y: 544)
)
rightEye.line(to: NSPoint(x: 562, y: 515))
rightEye.curve(
    to: NSPoint(x: 668, y: 527),
    controlPoint1: NSPoint(x: 600, y: 519),
    controlPoint2: NSPoint(x: 638, y: 523)
)
rightEye.close()

NSGraphicsContext.saveGraphicsState()
let eyeGlow = NSShadow()
eyeGlow.shadowColor = NSColor(srgbRed: 0.56, green: 0.48, blue: 1.0, alpha: 1.0)
eyeGlow.shadowBlurRadius = 24
eyeGlow.shadowOffset = .zero
eyeGlow.set()

let eyeGrad = NSGradient(
    starting: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1),
    ending: NSColor(srgbRed: 0.68, green: 0.62, blue: 1.0, alpha: 1)
)!
eyeGrad.draw(in: leftEye, angle: -90)
eyeGrad.draw(in: rightEye, angle: -90)
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.restoreGraphicsState()

let rep = NSBitmapImageRep(cgImage: cg.makeImage()!)
let png = rep.representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: output))
print("Generated \(output) (\(size)x\(size))")
