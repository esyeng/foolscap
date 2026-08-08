import AppKit

// Draws the app icon (a clapperboard) at one size and writes a PNG.
// Usage: makeicon <size> <output.png>

func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    let scale = size / 1024

    let inset = 96 * scale
    let body = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let rounded = NSBezierPath(roundedRect: body, xRadius: 180 * scale, yRadius: 180 * scale)

    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.20, alpha: 1),
        NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.11, alpha: 1),
    ])
    gradient?.draw(in: rounded, angle: -90)

    // Clapper bar across the top.
    NSGraphicsContext.saveGraphicsState()
    rounded.setClip()
    let barHeight = body.height * 0.30
    let bar = NSRect(x: body.minX, y: body.maxY - barHeight, width: body.width, height: barHeight)
    NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
    bar.fill()

    // Diagonal teeth.
    NSColor(calibratedRed: 0.13, green: 0.14, blue: 0.17, alpha: 1).setFill()
    let toothWidth = body.width / 6
    for index in 0..<7 {
        let path = NSBezierPath()
        let x = body.minX + CGFloat(index) * toothWidth - toothWidth * 0.5
        path.move(to: NSPoint(x: x, y: bar.minY))
        path.line(to: NSPoint(x: x + toothWidth * 0.46, y: bar.minY))
        path.line(to: NSPoint(x: x + toothWidth * 0.46 + barHeight * 0.42, y: bar.maxY))
        path.line(to: NSPoint(x: x + barHeight * 0.42, y: bar.maxY))
        path.close()
        path.fill()
    }

    // Script lines below the bar.
    NSColor(calibratedWhite: 0.85, alpha: 1).setFill()
    let lineHeight = 34 * scale
    let widths: [CGFloat] = [0.62, 0.44, 0.30, 0.52, 0.36]
    var y = bar.minY - 110 * scale
    for width in widths {
        let indent: CGFloat = width < 0.4 ? 0.28 : 0.10
        NSBezierPath(roundedRect: NSRect(x: body.minX + body.width * indent,
                                         y: y,
                                         width: body.width * width,
                                         height: lineHeight),
                     xRadius: lineHeight / 2, yRadius: lineHeight / 2).fill()
        y -= lineHeight * 2.1
    }
    NSGraphicsContext.restoreGraphicsState()

    image.unlockFocus()
    return image
}

let arguments = CommandLine.arguments
guard arguments.count == 3, let size = Double(arguments[1]) else {
    FileHandle.standardError.write("usage: makeicon <size> <output.png>\n".data(using: .utf8)!)
    exit(1)
}

let icon = drawIcon(size: CGFloat(size))
guard let tiff = icon.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    exit(1)
}
try! png.write(to: URL(fileURLWithPath: arguments[2]))
