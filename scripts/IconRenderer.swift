import AppKit

// Draws the MDBujo icon (a closed bullet journal: teal cover with spine, ribbon bookmark,
// elastic band and BuJo bullets on the front) at every size an .iconset needs.
// Usage: IconRenderer <output.iconset folder> <iPhone icon.png>

let output = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func rgb(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(calibratedRed: red, green: green, blue: blue, alpha: alpha)
}

// Runs the drawing with a drop shadow, then turns the shadow off again
func withShadow(alpha: CGFloat, offsetY: CGFloat, blur: CGFloat, _ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(calibratedWhite: 0, alpha: alpha)
    shadow.shadowOffset = NSSize(width: 0, height: offsetY)
    shadow.shadowBlurRadius = blur
    shadow.set()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}

/// The iPhone's icon fills its canvas and has no transparency: iOS rounds the corners itself.
func render(pixels: Int, fillsCanvas: Bool = false) -> Data {
    let size = CGFloat(pixels) * (fillsCanvas ? 1024 / 824 : 1)
    let detailed = pixels >= 64       // fine details only where they can be seen
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: fillsCanvas ? 3 : 4, hasAlpha: !fillsCanvas, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // The cover: a rounded square on Apple's icon grid (824 of 1024), with a drop shadow
    let inset = size * 100 / 1024
    if fillsCanvas {
        let shift = NSAffineTransform()
        shift.translateX(by: -inset, yBy: -inset)
        shift.concat()
    }
    let card = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = size * 0.185
    let cover = fillsCanvas ? NSBezierPath(rect: card) : NSBezierPath(roundedRect: card, xRadius: radius, yRadius: radius)
    withShadow(alpha: 0.35, offsetY: -size * 0.012, blur: size * 0.03) {
        rgb(0.05, 0.38, 0.35).setFill()
        cover.fill()
    }

    // Everything else stays inside the cover's outline
    NSGraphicsContext.saveGraphicsState()
    cover.addClip()

    // Teal leather, lighter at the top
    NSGradient(starting: rgb(0.11, 0.55, 0.49), ending: rgb(0.03, 0.32, 0.30))!
        .draw(in: cover, angle: -90)

    // Spine: a darker strip down the left, with a light crease where the cover bends
    let spine = NSRect(x: card.minX, y: card.minY, width: card.width * 0.13, height: card.height)
    NSColor(calibratedWhite: 0, alpha: 0.20).setFill()
    NSBezierPath(rect: spine).fill()
    NSColor(calibratedWhite: 1, alpha: 0.12).setFill()
    NSBezierPath(rect: NSRect(x: spine.maxX, y: card.minY, width: size * 0.006, height: card.height)).fill()

    // The elastic band that holds the notebook shut, near the right edge
    let band = NSRect(x: card.maxX - card.width * 0.16, y: card.minY,
                      width: card.width * 0.06, height: card.height)

    // Stitching around the cover's edge, stopping at the spine
    if detailed {
        let stitchInset = card.width * 0.045
        let stitchArea = NSRect(x: spine.maxX + stitchInset, y: card.minY + stitchInset,
                                width: card.maxX - stitchInset - spine.maxX - stitchInset,
                                height: card.height - stitchInset * 2)
        let stitchRadius = radius - stitchInset
        let stitches = NSBezierPath(roundedRect: stitchArea, xRadius: stitchRadius * 0.5,
                                    yRadius: stitchRadius * 0.5)
        stitches.lineWidth = size * 0.006
        stitches.lineCapStyle = .round
        let dash: [CGFloat] = [size * 0.018, size * 0.014]
        stitches.setLineDash(dash, count: 2, phase: 0)
        NSColor(calibratedWhite: 1, alpha: 0.28).setStroke()
        stitches.stroke()
    }

    // Ribbon bookmark hanging from the top, with a notched end
    let ribbonX = card.minX + card.width * 0.30
    let ribbonWidth = card.width * 0.07
    let ribbonBottom = card.maxY - card.height * 0.22
    let ribbon = NSBezierPath()
    ribbon.move(to: NSPoint(x: ribbonX, y: card.maxY))
    ribbon.line(to: NSPoint(x: ribbonX, y: ribbonBottom))
    ribbon.line(to: NSPoint(x: ribbonX + ribbonWidth / 2, y: ribbonBottom + card.height * 0.04))
    ribbon.line(to: NSPoint(x: ribbonX + ribbonWidth, y: ribbonBottom))
    ribbon.line(to: NSPoint(x: ribbonX + ribbonWidth, y: card.maxY))
    ribbon.close()
    withShadow(alpha: 0.3, offsetY: -size * 0.004, blur: size * 0.01) {
        rgb(0.99, 0.79, 0.26).setFill()
        ribbon.fill()
    }

    // Three bullets stamped on the cover in cream: done (×), open task (•), event (○),
    // centred in the space between the spine and the band
    let cream = rgb(0.98, 0.94, 0.84)
    let mark = size * 0.05            // half-size of each symbol
    let stroke = size * 0.03
    let barHeight = size * 0.038
    let left = spine.maxX + (band.minX - spine.maxX) * 0.18
    let right = band.minX - (band.minX - spine.maxX) * 0.14
    let symbolX = left + mark
    let barStart = symbolX + mark * 2.1
    let rowGap = card.height * 0.16
    let firstRowY = card.midY + rowGap * 0.75     // a little below centre, leaving room for the ribbon
    let lengths: [CGFloat] = [0.75, 1.0, 0.55]

    withShadow(alpha: 0.3, offsetY: -size * 0.004, blur: size * 0.006) {
        for index in 0..<3 {
            let centerY = firstRowY - rowGap * CGFloat(index)
            let center = NSPoint(x: symbolX, y: centerY)

            switch index {
            case 0:
                // Done: an ×
                let cross = NSBezierPath()
                let arm = mark * 0.78
                cross.move(to: NSPoint(x: center.x - arm, y: center.y - arm))
                cross.line(to: NSPoint(x: center.x + arm, y: center.y + arm))
                cross.move(to: NSPoint(x: center.x - arm, y: center.y + arm))
                cross.line(to: NSPoint(x: center.x + arm, y: center.y - arm))
                cross.lineWidth = stroke
                cross.lineCapStyle = .round
                cream.setStroke()
                cross.stroke()
            case 1:
                // Open task: a solid dot
                let dot = mark * 0.6
                cream.setFill()
                NSBezierPath(ovalIn: NSRect(x: center.x - dot, y: center.y - dot,
                                            width: dot * 2, height: dot * 2)).fill()
            default:
                // Event: a ring
                let ringRadius = mark * 0.66
                let ring = NSBezierPath(ovalIn: NSRect(x: center.x - ringRadius, y: center.y - ringRadius,
                                                       width: ringRadius * 2, height: ringRadius * 2))
                ring.lineWidth = stroke * 0.75
                cream.setStroke()
                ring.stroke()
            }

            // A line of "text" next to each bullet, the done one faded
            cream.withAlphaComponent(index == 0 ? 0.4 : 0.9).setFill()
            let bar = NSRect(x: barStart, y: centerY - barHeight / 2,
                             width: (right - barStart) * lengths[index], height: barHeight)
            NSBezierPath(roundedRect: bar, xRadius: barHeight / 2, yRadius: barHeight / 2).fill()
        }
    }

    // Draw the band on top, with a shadow so it sits above the cover
    withShadow(alpha: 0.4, offsetY: 0, blur: size * 0.012) {
        rgb(0.85, 0.30, 0.20).setFill()
        NSBezierPath(rect: band).fill()
    }

    // Shade the band left to right so it looks round, like real elastic
    NSGradient(colors: [rgb(0.72, 0.22, 0.15), rgb(0.95, 0.42, 0.30), rgb(0.70, 0.20, 0.14)])!
        .draw(in: band, angle: 0)

    // A thin light rim around the cover
    NSGraphicsContext.restoreGraphicsState()
    let rim = NSBezierPath(roundedRect: card.insetBy(dx: size * 0.002, dy: size * 0.002),
                           xRadius: radius - size * 0.002, yRadius: radius - size * 0.002)
    rim.lineWidth = size * 0.004
    NSColor(calibratedWhite: 1, alpha: 0.12).setStroke()
    if !fillsCanvas { rim.stroke() }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

// Every file an .iconset expects: 16…512 at 1x and 2x
for points in [16, 32, 128, 256, 512] {
    try! render(pixels: points).write(to: output.appendingPathComponent("icon_\(points)x\(points).png"))
    try! render(pixels: points * 2).write(to: output.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}

// The iPhone needs just one size
try! render(pixels: 1024, fillsCanvas: true).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
