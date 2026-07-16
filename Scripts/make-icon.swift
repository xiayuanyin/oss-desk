import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("usage: make-icon.swift OUTPUT.png\n", stderr)
    exit(1)
}

let size = NSSize(width: 1024, height: 1024)
let image = NSImage(size: size)
image.lockFocus()

let background = NSBezierPath(roundedRect: NSRect(origin: .zero, size: size), xRadius: 220, yRadius: 220)
NSColor(calibratedRed: 0.075, green: 0.09, blue: 0.11, alpha: 1).setFill()
background.fill()

let cylinder = NSBezierPath(roundedRect: NSRect(x: 180, y: 205, width: 664, height: 450), xRadius: 90, yRadius: 90)
NSColor(calibratedRed: 0.12, green: 0.51, blue: 0.86, alpha: 1).setFill()
cylinder.fill()

for y in [330.0, 460.0] {
    let line = NSBezierPath()
    line.move(to: NSPoint(x: 230, y: y))
    line.line(to: NSPoint(x: 794, y: y))
    line.lineWidth = 18
    NSColor.white.withAlphaComponent(0.75).setStroke()
    line.stroke()
}

let cloud = NSBezierPath()
cloud.appendOval(in: NSRect(x: 270, y: 575, width: 240, height: 240))
cloud.appendOval(in: NSRect(x: 420, y: 635, width: 300, height: 300))
cloud.appendOval(in: NSRect(x: 600, y: 575, width: 180, height: 180))
cloud.appendRect(NSRect(x: 360, y: 575, width: 330, height: 180))
NSColor.white.setFill()
cloud.fill()

let indicator = NSBezierPath(ovalIn: NSRect(x: 710, y: 250, width: 62, height: 62))
NSColor(calibratedRed: 0.35, green: 0.84, blue: 0.55, alpha: 1).setFill()
indicator.fill()

image.unlockFocus()
guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fputs("failed to render icon\n", stderr)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
