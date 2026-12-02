// Generated, fictional OCR fixtures only; never opens an application window.
import AppKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 4 else { exit(2) }
let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: 480, pixelsHigh: 60,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
    isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
NSColor(calibratedRed: 0.10, green: 0.16, blue: 0.32, alpha: 1).setFill()
NSBezierPath(rect: NSRect(x: 0, y: 0, width: 480, height: 60)).fill()
NSColor(calibratedRed: 0.88, green: 0.20, blue: 0.26, alpha: 1).setFill()
NSBezierPath(roundedRect: NSRect(x: 385, y: 10, width: 85, height: 40), xRadius: 12, yRadius: 12).fill()
let attributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.boldSystemFont(ofSize: 14), .foregroundColor: NSColor.white
]
(arguments[3] as NSString).draw(at: NSPoint(x: 35, y: 22), withAttributes: attributes)
let label = arguments[2] as NSString
let size = label.size(withAttributes: attributes)
label.draw(at: NSPoint(x: 427.5 - size.width / 2, y: 30 - size.height / 2), withAttributes: attributes)
NSGraphicsContext.restoreGraphicsState()
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: arguments[1]))
