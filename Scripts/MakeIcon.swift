import AppKit

let size = 1024
let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                             bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
let dark = NSColor(srgbRed: 0.075, green: 0.115, blue: 0.091, alpha: 1)
let gold = NSColor(srgbRed: 0.89, green: 0.755, blue: 0.47, alpha: 1)
let background = NSBezierPath(roundedRect: NSRect(x: 69, y: 69, width: 886, height: 886), xRadius: 200, yRadius: 200)
dark.setFill()
background.fill()
let edge = NSBezierPath(roundedRect: NSRect(x: 106, y: 106, width: 812, height: 812), xRadius: 160, yRadius: 160)
NSColor(srgbRed: 0.17, green: 0.23, blue: 0.187, alpha: 1).setStroke()
edge.lineWidth = 5
edge.stroke()
let paper = NSBezierPath(roundedRect: NSRect(x: 285, y: 244, width: 454, height: 536), xRadius: 57, yRadius: 57)
gold.setFill()
paper.fill()
dark.setFill()
for (y, width) in [(625, 259), (514, 218), (403, 145)] {
    NSBezierPath(roundedRect: NSRect(x: 379, y: y, width: width, height: 23), xRadius: 11, yRadius: 11).fill()
}
NSGraphicsContext.restoreGraphicsState()
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
