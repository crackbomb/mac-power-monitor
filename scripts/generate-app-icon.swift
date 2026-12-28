import AppKit
import Foundation

// Vector source, rendered at physical iconset dimensions regardless of display scale.
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for size in [16,32,128,256,512] {
    for scale in 1...2 {
        let pixels = size * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: image)!
        NSGraphicsContext.current = context
        let factor = CGFloat(pixels) / 1024
        context.cgContext.scaleBy(x: factor, y: factor)
        drawIcon(small: pixels <= 32)
        context.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try image.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
    }
}

func rgb(_ hex: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: a)
}

func drawIcon(small: Bool) {
    let base = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 187, yRadius: 187)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = rgb(0x001411, 0.4)
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.shadowBlurRadius = 20
    shadow.set()
    rgb(0x0b2424).setFill()
    base.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [rgb(0x194840), rgb(0x102e2e), rgb(0x0b2024)])?.draw(in: base, angle: -77)
    rgb(0xa8f7dd, 0.24).setStroke()
    base.lineWidth = 6
    base.stroke()

    if !small {
        for i in 0..<13 {
            for j in 0..<13 {
                let x = 212 + CGFloat(i * 50)
                let y = 212 + CGFloat(j * 50)
                rgb(0xabefdf, 0.24).setFill()
                NSBezierPath(ovalIn: NSRect(x: x - 3, y: y - 3, width: 6, height: 6)).fill()
            }
        }
    }
    let wave = NSBezierPath()
    wave.move(to: CGPoint(x: 211, y: 471))
    wave.line(to: CGPoint(x: 353, y: 471))
    wave.line(to: CGPoint(x: 453, y: 739))
    wave.line(to: CGPoint(x: 574, y: 296))
    wave.line(to: CGPoint(x: 658, y: 530))
    wave.line(to: CGPoint(x: 796, y: 530))
    wave.lineJoinStyle = .round
    wave.lineCapStyle = .round
    wave.lineWidth = small ? 80 : 61
    NSGraphicsContext.saveGraphicsState()
    let glow = NSShadow()
    glow.shadowColor = rgb(0x42e7af, 0.65)
    glow.shadowOffset = .zero
    glow.shadowBlurRadius = 43
    glow.set()
    rgb(0x6af3bc).setStroke()
    wave.stroke()
    NSGraphicsContext.restoreGraphicsState()
    let end = NSBezierPath(ovalIn: NSRect(x: 740, y: 474, width: 112, height: 112))
    rgb(0xabffdf).setFill()
    end.fill()
    if !small {
        rgb(0x15755f).setFill()
        NSBezierPath(ovalIn: NSRect(x: 774, y: 508, width: 44, height: 44)).fill()
    }
}
