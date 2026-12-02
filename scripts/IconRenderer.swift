import AppKit

// Draws the MDBujo icon (a notebook page with BuJo bullets) at every size an .iconset needs.
// Usage: IconRenderer <output.iconset folder>

let output = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func render(pixels: Int) -> Data {
    let size = CGFloat(pixels)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // Rounded square in a warm paper colour, inset like macOS icons
    let inset = size * 0.1
    let card = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let shape = NSBezierPath(roundedRect: card, xRadius: size * 0.18, yRadius: size * 0.18)
    NSGradient(starting: NSColor(calibratedRed: 0.99, green: 0.97, blue: 0.92, alpha: 1),
               ending: NSColor(calibratedRed: 0.93, green: 0.90, blue: 0.83, alpha: 1))!
        .draw(in: shape, angle: -90)

    // Dot grid, like a bullet journal page
    NSColor(calibratedWhite: 0.55, alpha: 0.35).setFill()
    let step = card.width / 9
    for row in 1..<9 {
        for column in 1..<9 {
            let dot = size * 0.006
            NSBezierPath(ovalIn: NSRect(x: card.minX + CGFloat(column) * step - dot,
                                        y: card.minY + CGFloat(row) * step - dot,
                                        width: dot * 2, height: dot * 2)).fill()
        }
    }

    // Three bullets drawn as shapes of equal size: done (×), open task (•), event (○)
    let green = NSColor(calibratedRed: 0.20, green: 0.62, blue: 0.35, alpha: 1)
    let ink = NSColor(calibratedWhite: 0.15, alpha: 1)
    let orange = NSColor(calibratedRed: 0.90, green: 0.50, blue: 0.12, alpha: 1)
    let mark = size * 0.075          // half-size of each symbol
    let stroke = size * 0.028
    let symbolX = card.minX + step * 1.6

    for index in 0..<3 {
        let centerY = card.maxY - step * CGFloat(2 + index * 2)
        let center = NSPoint(x: symbolX, y: centerY)

        switch index {
        case 0:
            // Done: an × in green
            let cross = NSBezierPath()
            let arm = mark * 0.8
            cross.move(to: NSPoint(x: center.x - arm, y: center.y - arm))
            cross.line(to: NSPoint(x: center.x + arm, y: center.y + arm))
            cross.move(to: NSPoint(x: center.x - arm, y: center.y + arm))
            cross.line(to: NSPoint(x: center.x + arm, y: center.y - arm))
            cross.lineWidth = stroke
            cross.lineCapStyle = .round
            green.setStroke()
            cross.stroke()
        case 1:
            // Open task: a solid dot
            ink.setFill()
            let radius = mark * 0.55
            NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius,
                                        width: radius * 2, height: radius * 2)).fill()
        default:
            // Event: an orange ring
            let radius = mark * 0.75
            let ring = NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius,
                                                   width: radius * 2, height: radius * 2))
            ring.lineWidth = stroke
            orange.setStroke()
            ring.stroke()
        }

        // A line of "text" next to each bullet (the done one faded)
        NSColor(calibratedWhite: 0.25, alpha: index == 0 ? 0.25 : 0.7).setFill()
        let barHeight = size * 0.04
        let bar = NSRect(x: symbolX + step * 1.1, y: centerY - barHeight / 2,
                         width: step * (index == 1 ? 4.8 : 3.8), height: barHeight)
        NSBezierPath(roundedRect: bar, xRadius: barHeight / 2, yRadius: barHeight / 2).fill()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

// Every file an .iconset expects: 16…512 at 1x and 2x
for points in [16, 32, 128, 256, 512] {
    try! render(pixels: points).write(to: output.appendingPathComponent("icon_\(points)x\(points).png"))
    try! render(pixels: points * 2).write(to: output.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
