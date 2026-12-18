import AppKit

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: generate-doc-icon.swift <app-icon.png> <output.png>\n", stderr)
    exit(1)
}

let appIconPath = CommandLine.arguments[1]
let outputPath = CommandLine.arguments[2]
let size = 1024

guard let appIcon = NSImage(contentsOfFile: appIconPath) else {
    fputs("Failed to load app icon at \(appIconPath)\n", stderr)
    exit(1)
}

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

// Document page geometry with folded top-right corner
let left: CGFloat = 160
let right: CGFloat = 864
let bottom: CGFloat = 68
let top: CGFloat = 956
let cornerRadius: CGFloat = 64
let foldSize: CGFloat = 180

let pagePath = NSBezierPath()
pagePath.move(to: NSPoint(x: left + cornerRadius, y: top))
pagePath.line(to: NSPoint(x: right - foldSize, y: top))
pagePath.line(to: NSPoint(x: right, y: top - foldSize))
pagePath.line(to: NSPoint(x: right, y: bottom + cornerRadius))
pagePath.curve(
    to: NSPoint(x: right - cornerRadius, y: bottom),
    controlPoint1: NSPoint(x: right, y: bottom + cornerRadius * 0.45),
    controlPoint2: NSPoint(x: right - cornerRadius * 0.45, y: bottom)
)
pagePath.line(to: NSPoint(x: left + cornerRadius, y: bottom))
pagePath.curve(
    to: NSPoint(x: left, y: bottom + cornerRadius),
    controlPoint1: NSPoint(x: left + cornerRadius * 0.45, y: bottom),
    controlPoint2: NSPoint(x: left, y: bottom + cornerRadius * 0.45)
)
pagePath.line(to: NSPoint(x: left, y: top - cornerRadius))
pagePath.curve(
    to: NSPoint(x: left + cornerRadius, y: top),
    controlPoint1: NSPoint(x: left, y: top - cornerRadius * 0.45),
    controlPoint2: NSPoint(x: left + cornerRadius * 0.45, y: top)
)
pagePath.close()

// Page drop shadow
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowOffset = NSSize(width: 0, height: -18)
shadow.shadowBlurRadius = 36
shadow.shadowColor = NSColor(srgbRed: 0.08, green: 0.07, blue: 0.22, alpha: 0.28)
shadow.set()
NSColor.white.setFill()
pagePath.fill()
NSGraphicsContext.restoreGraphicsState()

// Page gradient fill
NSGraphicsContext.saveGraphicsState()
pagePath.addClip()
NSGradient(
    starting: NSColor(srgbRed: 0.99, green: 0.99, blue: 1.0, alpha: 1),
    ending: NSColor(srgbRed: 0.93, green: 0.94, blue: 0.99, alpha: 1)
)!.draw(in: NSRect(x: left, y: bottom, width: right - left, height: top - bottom), angle: -90)
NSGraphicsContext.restoreGraphicsState()

// Page border
NSColor(srgbRed: 0.78, green: 0.80, blue: 0.92, alpha: 1).setStroke()
pagePath.lineWidth = 6
pagePath.stroke()

// Folded corner flap
let flap = NSBezierPath()
flap.move(to: NSPoint(x: right - foldSize, y: top))
flap.line(to: NSPoint(x: right - foldSize, y: top - foldSize + 24))
flap.curve(
    to: NSPoint(x: right - foldSize + 24, y: top - foldSize),
    controlPoint1: NSPoint(x: right - foldSize, y: top - foldSize + 8),
    controlPoint2: NSPoint(x: right - foldSize + 8, y: top - foldSize)
)
flap.line(to: NSPoint(x: right, y: top - foldSize))
flap.close()

NSColor(srgbRed: 0.86, green: 0.88, blue: 0.97, alpha: 1).setFill()
flap.fill()
NSColor(srgbRed: 0.76, green: 0.78, blue: 0.91, alpha: 1).setStroke()
flap.lineWidth = 5
flap.stroke()

// Center GhostPaste app badge
let badgeRect = NSRect(x: 312, y: 344, width: 400, height: 400)
appIcon.draw(in: badgeRect)

// Bottom extension pill
let pillRect = NSRect(x: 248, y: 152, width: 528, height: 108)
let pill = NSBezierPath(roundedRect: pillRect, xRadius: 34, yRadius: 34)
NSColor(srgbRed: 0.29, green: 0.24, blue: 0.88, alpha: 1).setFill()
pill.fill()

let label = ".GHOSTPASTE"
let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 52, weight: .bold),
    .foregroundColor: NSColor.white,
    .kern: 2.0
]
let textSize = label.size(withAttributes: attrs)
let textPoint = NSPoint(
    x: pillRect.midX - textSize.width / 2,
    y: pillRect.midY - textSize.height / 2 - 2
)
label.draw(at: textPoint, withAttributes: attrs)

NSGraphicsContext.restoreGraphicsState()

guard let image = cg.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: image)
rep.size = NSSize(width: size, height: size)
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: outputPath))
print("Generated \(outputPath) (\(size)x\(size))")
