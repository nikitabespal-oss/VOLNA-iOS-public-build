import AppKit
import Foundation

let destination = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("ios/Volna/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
let image = NSImage(size: NSSize(width: 1024, height: 1024))
image.lockFocus()
NSColor(calibratedRed: 0.035, green: 0.04, blue: 0.055, alpha: 1).setFill()
NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1024, height: 1024)).fill()
for row in 0..<3 {
    let path = NSBezierPath()
    path.move(to: NSPoint(x: 180, y: CGFloat(370 + row * 145)))
    path.curve(to: NSPoint(x: 844, y: CGFloat(370 + row * 145)), controlPoint1: NSPoint(x: 370, y: CGFloat(610 + row * 100)), controlPoint2: NSPoint(x: 640, y: CGFloat(130 + row * 170)))
    path.lineWidth = 52; path.lineCapStyle = .round
    NSColor.white.setStroke(); path.stroke()
}
image.unlockFocus()
let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
try bitmap.representation(using: .png, properties: [:])!.write(to: destination)
print("Generated VOLNA icon")
