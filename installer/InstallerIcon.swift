import AppKit

let size = NSSize(width: 1024, height: 1024)
let image = NSImage(size: size)
image.lockFocus()
let bounds = NSRect(origin: .zero, size: size)
let card = NSBezierPath(roundedRect: bounds.insetBy(dx: 30, dy: 30), xRadius: 220, yRadius: 220)
NSGradient(colors: [NSColor(calibratedRed: 0.10, green: 0.53, blue: 0.98, alpha: 1),
                    NSColor(calibratedRed: 0.08, green: 0.25, blue: 0.70, alpha: 1)])!.draw(in: card, angle: -45)

let chip = NSBezierPath(roundedRect: NSRect(x: 290, y: 300, width: 440, height: 420), xRadius: 80, yRadius: 80)
NSColor.white.withAlphaComponent(0.96).setStroke()
chip.lineWidth = 34
chip.stroke()
let inner = NSBezierPath(roundedRect: NSRect(x: 390, y: 400, width: 240, height: 220), xRadius: 36, yRadius: 36)
NSColor.white.withAlphaComponent(0.96).setStroke()
inner.lineWidth = 28
inner.stroke()

for x in stride(from: 350, through: 670, by: 80) {
    let top = NSBezierPath(); top.move(to: NSPoint(x: x, y: 720)); top.line(to: NSPoint(x: x, y: 800)); top.lineWidth = 28; top.stroke()
    let bottom = NSBezierPath(); bottom.move(to: NSPoint(x: x, y: 220)); bottom.line(to: NSPoint(x: x, y: 300)); bottom.lineWidth = 28; bottom.stroke()
}
for y in stride(from: 360, through: 660, by: 75) {
    let left = NSBezierPath(); left.move(to: NSPoint(x: 210, y: y)); left.line(to: NSPoint(x: 290, y: y)); left.lineWidth = 28; left.stroke()
    let right = NSBezierPath(); right.move(to: NSPoint(x: 730, y: y)); right.line(to: NSPoint(x: 810, y: y)); right.lineWidth = 28; right.stroke()
}

let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: 430, y: 510)); arrow.line(to: NSPoint(x: 585, y: 510))
arrow.line(to: NSPoint(x: 535, y: 560)); arrow.move(to: NSPoint(x: 585, y: 510)); arrow.line(to: NSPoint(x: 535, y: 460))
NSColor(calibratedRed: 1, green: 0.61, blue: 0.12, alpha: 1).setStroke()
arrow.lineWidth = 34; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round; arrow.stroke()
image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fatalError("Could not render installer icon")
}
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]), options: .atomic)
