// Draws the artwork layers of Support/AppIcon.icon as 1024 x 1024 transparent PNGs.
// Plain geometry on purpose: SF Symbols may not be used in app icons.
//   swift scripts/draw-icon-layers.swift Support/AppIcon.icon/Assets
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let size = 1024.0

func png(_ name: String, _ draw: (CGContext) -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let cg = NSGraphicsContext.current!.cgContext
    // Origin at the centre, y up.
    cg.translateBy(x: size / 2, y: size / 2)
    draw(cg)
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
}

/// One earbud: a rounded bud with its stem hanging down and slightly outwards. `side` is -1 or +1.
func earbud(_ cg: CGContext, side: CGFloat) {
    cg.saveGState()
    cg.translateBy(x: side * 112, y: 92)
    cg.scaleBy(x: 0.76, y: 0.76)
    cg.rotate(by: side * 0.14)
    let path = CGMutablePath()
    // Stem.
    path.addRoundedRect(in: CGRect(x: -50, y: -290, width: 100, height: 290), cornerWidth: 50, cornerHeight: 50)
    // Bud.
    path.addEllipse(in: CGRect(x: -120, y: -70, width: 240, height: 220))
    cg.addPath(path)
    cg.setFillColor(NSColor.white.cgColor)
    cg.fillPath()
    cg.restoreGState()
}

png("buds.png") { cg in
    earbud(cg, side: -1)
    earbud(cg, side: 1)
}

/// The switch: two arcs around the earbuds, each ending in an arrowhead, like a sync glyph.
png("switch.png") { cg in
    cg.setStrokeColor(NSColor.white.cgColor)
    cg.setFillColor(NSColor.white.cgColor)
    cg.setLineWidth(42)
    cg.setLineCap(.round)
    let radius = 318.0
    let degrees = { (d: Double) in CGFloat(d * .pi / 180) }
    for (from, to) in [(32.0, 158.0), (212.0, 338.0)] {
        cg.addArc(center: .zero, radius: radius, startAngle: degrees(from), endAngle: degrees(to), clockwise: false)
        cg.strokePath()
        // Arrowhead at the end of the arc, pointing on around the circle.
        let a = degrees(to)
        let tip = CGPoint(x: radius * cos(a), y: radius * sin(a))
        let tangent = CGPoint(x: -sin(a), y: cos(a))
        let normal = CGPoint(x: cos(a), y: sin(a))
        let head = CGMutablePath()
        head.move(to: CGPoint(x: tip.x + tangent.x * 78, y: tip.y + tangent.y * 78))
        head.addLine(to: CGPoint(x: tip.x + normal.x * 68 - tangent.x * 18, y: tip.y + normal.y * 68 - tangent.y * 18))
        head.addLine(to: CGPoint(x: tip.x - normal.x * 68 - tangent.x * 18, y: tip.y - normal.y * 68 - tangent.y * 18))
        head.closeSubpath()
        cg.addPath(head)
        cg.fillPath()
    }
}
print("layers written to \(out.path)")
