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

/// One stem earbud in its own coordinates: the bud centred on the origin, the stem hanging down and
/// narrowing towards its rounded end. `tip` is kept for a side-specific detail; the silhouette is shared.
func earbudPath(tip: CGFloat) -> CGPath {
    let path = CGMutablePath()
    // Bud: a slightly flattened oval.
    path.addEllipse(in: CGRect(x: -135, y: -112, width: 270, height: 236))
    // Stem: wide where it meets the bud, narrow and round at the bottom.
    let stem = CGMutablePath()
    stem.move(to: CGPoint(x: -66, y: -40))
    stem.addCurve(to: CGPoint(x: -46, y: -350), control1: CGPoint(x: -62, y: -160), control2: CGPoint(x: -50, y: -280))
    stem.addArc(center: CGPoint(x: 0, y: -350), radius: 46, startAngle: .pi, endAngle: 0, clockwise: false)
    stem.addCurve(to: CGPoint(x: 66, y: -40), control1: CGPoint(x: 50, y: -280), control2: CGPoint(x: 62, y: -160))
    stem.closeSubpath()
    path.addPath(stem)
    return path
}

func drawEarbud(_ cg: CGContext, at point: CGPoint, angle: CGFloat, scale: CGFloat, tip: CGFloat) {
    cg.saveGState()
    cg.translateBy(x: point.x, y: point.y)
    cg.rotate(by: angle)
    cg.scaleBy(x: scale, y: scale)
    cg.addPath(earbudPath(tip: tip))
    cg.setFillColor(NSColor.white.cgColor)
    cg.fillPath()
    cg.restoreGState()
}

// The pair at a three-quarter view: one in front and larger, one behind, higher and smaller.
png("bud-front.png") { cg in
    drawEarbud(cg, at: CGPoint(x: -66, y: 96), angle: 0.16, scale: 0.84, tip: 1)
}
png("bud-back.png") { cg in
    drawEarbud(cg, at: CGPoint(x: 122, y: 160), angle: 0.16, scale: 0.68, tip: 1)
}

/// The switch: one sweeping arrow under the pair, thin at its tail and full at its head.
png("arrow.png") { cg in
    let centre = CGPoint(x: 16, y: 4)
    let radius = 338.0
    // From the lower left, under the pair, up the right side, ending at the upper right.
    let startAngle = 1.10 * Double.pi, endAngle = 2.25 * Double.pi
    let steps = 80
    var outer: [CGPoint] = [], inner: [CGPoint] = []
    for i in 0...steps {
        let t = Double(i) / Double(steps)
        let a = startAngle + (endAngle - startAngle) * t
        // Eased taper: hairline at the tail, 46 wide at the head.
        let half = 4 + 19 * (1 - pow(1 - t, 2))
        let dir = CGPoint(x: cos(a), y: sin(a))
        outer.append(CGPoint(x: centre.x + dir.x * (radius + half), y: centre.y + dir.y * (radius + half)))
        inner.append(CGPoint(x: centre.x + dir.x * (radius - half), y: centre.y + dir.y * (radius - half)))
    }
    // One subpath: along the outer edge, back along the inner one.
    let body = CGMutablePath()
    body.move(to: outer[0])
    for point in outer.dropFirst() { body.addLine(to: point) }
    for point in inner.reversed() { body.addLine(to: point) }
    body.closeSubpath()
    cg.addPath(body)

    // Arrowhead at the end, pointing on along the arc.
    let a = endAngle
    let tip = CGPoint(x: centre.x + radius * cos(a), y: centre.y + radius * sin(a))
    let tangent = CGPoint(x: -sin(a), y: cos(a))
    let normal = CGPoint(x: cos(a), y: sin(a))
    let head = CGMutablePath()
    head.move(to: CGPoint(x: tip.x + tangent.x * 96, y: tip.y + tangent.y * 96))
    head.addQuadCurve(to: CGPoint(x: tip.x + normal.x * 74 - tangent.x * 22, y: tip.y + normal.y * 74 - tangent.y * 22),
                      control: CGPoint(x: tip.x + normal.x * 30 + tangent.x * 40, y: tip.y + normal.y * 30 + tangent.y * 40))
    head.addLine(to: CGPoint(x: tip.x - tangent.x * 4, y: tip.y - tangent.y * 4))
    head.addLine(to: CGPoint(x: tip.x - normal.x * 74 - tangent.x * 22, y: tip.y - normal.y * 74 - tangent.y * 22))
    head.addQuadCurve(to: CGPoint(x: tip.x + tangent.x * 96, y: tip.y + tangent.y * 96),
                      control: CGPoint(x: tip.x - normal.x * 30 + tangent.x * 40, y: tip.y - normal.y * 30 + tangent.y * 40))
    head.closeSubpath()
    cg.addPath(head)
    cg.setFillColor(NSColor.white.cgColor)
    cg.fillPath()
}

/// A soft light behind the pair, so the glass has something brighter to bend.
png("glow.png") { cg in
    let colors = [NSColor(white: 1, alpha: 0.55).cgColor, NSColor(white: 1, alpha: 0).cgColor] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1])!
    cg.drawRadialGradient(gradient, startCenter: CGPoint(x: 20, y: 90), startRadius: 0,
                          endCenter: CGPoint(x: 20, y: 90), endRadius: 430, options: [])
}
print("layers written to \(out.path)")
