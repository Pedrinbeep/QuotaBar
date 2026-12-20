// Genera Resources/AppIcon.icns: un reloj de arena (cuota que se gasta y se recarga cada ventana).
// Uso: swift scripts/make-icon.swift
import AppKit

func draw(_ size: CGFloat) -> NSBitmapImageRep {
    let px = Int(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: size / 1024, y: size / 1024)

    // Fondo: squircle estándar de macOS (824 pt dentro de 1024).
    let bg = NSRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = NSBezierPath(roundedRect: bg, xRadius: 185, yRadius: 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    NSColor(calibratedRed: 0.06, green: 0.15, blue: 0.24, alpha: 1).setFill()
    squircle.fill()
    ctx.restoreGState()
    squircle.addClip()
    NSGradient(colors: [NSColor(calibratedRed: 0.13, green: 0.33, blue: 0.47, alpha: 1),
                        NSColor(calibratedRed: 0.05, green: 0.13, blue: 0.22, alpha: 1)])!.draw(in: bg, angle: -90)

    // Anillo de progreso alrededor (la "cuota"), 70 % lleno.
    let center = NSPoint(x: 512, y: 512)
    let ring = NSBezierPath()
    ring.appendArc(withCenter: center, radius: 330, startAngle: 0, endAngle: 360)
    ring.lineWidth = 34
    NSColor.white.withAlphaComponent(0.10).setStroke()
    ring.stroke()
    let prog = NSBezierPath()
    prog.appendArc(withCenter: center, radius: 330, startAngle: 90, endAngle: 90 - 360 * 0.70, clockwise: true)
    prog.lineWidth = 34
    prog.lineCapStyle = .round
    NSColor(calibratedRed: 0.98, green: 0.74, blue: 0.30, alpha: 1).setStroke()
    prog.stroke()

    // Reloj de arena.
    let top: CGFloat = 700, bottom: CGFloat = 324, half: CGFloat = 150, neck: CGFloat = 22
    func bulb(_ yEdge: CGFloat, _ dir: CGFloat) -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 512 - half, y: yEdge))
        p.line(to: NSPoint(x: 512 + half, y: yEdge))
        p.curve(to: NSPoint(x: 512 + neck, y: 512), controlPoint1: NSPoint(x: 512 + half, y: 512 + dir * 90), controlPoint2: NSPoint(x: 512 + neck, y: 512 + dir * 60))
        p.line(to: NSPoint(x: 512 - neck, y: 512))
        p.curve(to: NSPoint(x: 512 - half, y: yEdge), controlPoint1: NSPoint(x: 512 - neck, y: 512 + dir * 60), controlPoint2: NSPoint(x: 512 - half, y: 512 + dir * 90))
        p.close()
        return p
    }
    let glass = bulb(top, 1); glass.append(bulb(bottom, -1))
    NSColor.white.withAlphaComponent(0.16).setFill()
    glass.fill()

    let sand = NSGradient(colors: [NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.42, alpha: 1),
                                   NSColor(calibratedRed: 0.95, green: 0.58, blue: 0.20, alpha: 1)])!
    // Arena arriba (lo que queda).
    ctx.saveGState(); bulb(top, 1).addClip()
    sand.draw(in: NSRect(x: 300, y: 512, width: 424, height: 120), angle: -90)
    ctx.restoreGState()
    // Hilo de arena y montón abajo.
    ctx.saveGState(); bulb(bottom, -1).addClip()
    let pile = NSBezierPath()
    pile.move(to: NSPoint(x: 340, y: bottom)); pile.line(to: NSPoint(x: 684, y: bottom))
    pile.curve(to: NSPoint(x: 512, y: 430), controlPoint1: NSPoint(x: 640, y: 380), controlPoint2: NSPoint(x: 560, y: 430))
    pile.curve(to: NSPoint(x: 340, y: bottom), controlPoint1: NSPoint(x: 464, y: 430), controlPoint2: NSPoint(x: 384, y: 380))
    sand.draw(in: pile, angle: -90)
    ctx.restoreGState()
    NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.38, alpha: 1).setFill()
    NSRect(x: 507, y: 420, width: 10, height: 92).fill()

    glass.lineWidth = 16
    glass.lineJoinStyle = .round
    NSColor.white.withAlphaComponent(0.92).setStroke()
    glass.stroke()
    // Tapas.
    NSColor.white.setFill()
    for y in [top, bottom - 34] { NSBezierPath(roundedRect: NSRect(x: 512 - half - 34, y: y, width: (half + 34) * 2, height: 34), xRadius: 17, yRadius: 17).fill() }

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let set = root.appendingPathComponent("build/AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(s)x\(s).png" : "icon_\(s)x\(s)@2x.png"
        try! draw(CGFloat(s * scale)).representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent(name))
    }
}
try! draw(1024).representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent("Resources/AppIcon.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try! p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "Resources/AppIcon.icns generado" : "iconutil falló")
