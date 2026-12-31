// Draws the app icon: the Colorado flag's C, cuffed and chained shut around burning money.
// Usage: swift make-icon.swift <size> <output.png>
import AppKit

let size = Int(CommandLine.arguments[1])!, output = CommandLine.arguments[2]
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
c.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
func rgb(_ hex: Int) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(hex >> 16) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, 1])!
}
let blue = rgb(0x002868), red = rgb(0xBF0A30), gold = rgb(0xFFD700), dark = rgb(0x1B2027)
let steel = CGGradient(colorsSpace: space, colors: [rgb(0xF4F6F8), rgb(0xA9B2BC), rgb(0x67717D)] as CFArray, locations: [0, 0.5, 1])!

// Flag stripes
c.setFillColor(blue); c.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
c.setFillColor(rgb(0xFFFFFF)); c.fill(CGRect(x: 0, y: 341, width: 1024, height: 342))

c.translateBy(x: 500, y: 512)
let inner: CGFloat = 176, outer: CGFloat = 372, middle = (inner + outer) / 2, gap = CGFloat.pi * 0.235

// The C
let letter = CGMutablePath()
letter.addArc(center: .zero, radius: outer, startAngle: gap, endAngle: -gap, clockwise: false)
letter.addArc(center: .zero, radius: inner, startAngle: -gap, endAngle: gap, clockwise: true)
letter.closeSubpath()
c.setFillColor(red); c.addPath(letter); c.fillPath()

// The gold disc, with a burning bill on it
c.setFillColor(gold); c.fillEllipse(in: CGRect(x: -inner, y: -inner, width: inner * 2, height: inner * 2))
c.saveGState()
c.translateBy(x: -6, y: -4)

/// Three tongues of fire rising from y = 0, 200 wide and 200 tall.
func flame(x: CGFloat, y: CGFloat, scale: CGFloat, _ color: CGColor, outline: Bool = false) {
    func p(_ a: CGFloat, _ b: CGFloat) -> CGPoint { CGPoint(x: x + a * scale, y: y + b * scale) }
    let f = CGMutablePath()
    f.move(to: p(-86, 0))
    f.addCurve(to: p(-84, 128), control1: p(-122, 50), control2: p(-82, 78))
    f.addCurve(to: p(-44, 84), control1: p(-62, 118), control2: p(-48, 104))
    f.addCurve(to: p(6, 204), control1: p(-42, 134), control2: p(-6, 150))
    f.addCurve(to: p(46, 92), control1: p(46, 168), control2: p(56, 132))
    f.addCurve(to: p(82, 142), control1: p(66, 102), control2: p(80, 118))
    f.addCurve(to: p(86, 0), control1: p(112, 92), control2: p(116, 44))
    f.closeSubpath()
    if outline { c.addPath(f); c.setStrokeColor(dark); c.setLineWidth(18); c.setLineJoin(.round); c.strokePath() }
    c.setFillColor(color); c.addPath(f); c.fillPath()
}
flame(x: 0, y: -48, scale: 1, rgb(0xE8390E), outline: true)
flame(x: 0, y: -48, scale: 0.76, rgb(0xFF8A00))
flame(x: 0, y: -48, scale: 0.5, rgb(0xFFE45C))

// The bill, its top edge burnt away
c.translateBy(x: 0, y: -62); c.rotate(by: 0.1)
let bill = CGMutablePath()
bill.move(to: CGPoint(x: -124, y: -62)); bill.addLine(to: CGPoint(x: 124, y: -62))
for (x, y) in [(124, 38), (100, 54), (78, 36), (52, 50), (26, 34), (0, 48), (-26, 32), (-52, 50), (-80, 36), (-102, 56), (-124, 40)] as [(CGFloat, CGFloat)] { bill.addLine(to: CGPoint(x: x, y: y)) }
bill.closeSubpath()
c.addPath(bill); c.setStrokeColor(dark); c.setLineWidth(20); c.setLineJoin(.round); c.strokePath()
c.setFillColor(rgb(0x2E8B57)); c.addPath(bill); c.fillPath()
c.setFillColor(rgb(0xE6F4E4)); c.fillEllipse(in: CGRect(x: -47, y: -56, width: 94, height: 94))
for x in [CGFloat(-86), 86] { c.fillEllipse(in: CGRect(x: x - 13, y: -22, width: 26, height: 26)) }
let sign = CTLineCreateWithAttributedString(NSAttributedString(string: "$", attributes: [.font: NSFont.systemFont(ofSize: 92, weight: .black), .foregroundColor: NSColor(cgColor: rgb(0x14532D))!]))
let box = CTLineGetBoundsWithOptions(sign, .useGlyphPathBounds)
c.textPosition = CGPoint(x: -box.midX, y: -9 - box.midY); CTLineDraw(sign, c)
c.restoreGState()

/// Fills a path with steel shading and a dark outline.
func metal(_ path: CGPath, evenOdd: Bool = false, from: CGPoint, to: CGPoint) {
    c.addPath(path); c.setStrokeColor(dark); c.setLineWidth(22); c.setLineJoin(.round); c.strokePath()
    c.saveGState(); c.addPath(path); c.clip(using: evenOdd ? .evenOdd : .winding)
    c.drawLinearGradient(steel, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]); c.restoreGState()
}
func placed(at angle: CGFloat, radius: CGFloat, _ draw: () -> Void) {
    c.saveGState(); c.translateBy(x: cos(angle) * radius, y: sin(angle) * radius); c.rotate(by: angle); draw(); c.restoreGState()
}

// The chain closes the C's gap: open links, joined by links seen edge-on
let chain: CGFloat = 288
func open(_ angle: CGFloat) {
    placed(at: angle, radius: chain) {
        let p = CGMutablePath()
        p.addRoundedRect(in: CGRect(x: -54, y: -80, width: 108, height: 160), cornerWidth: 54, cornerHeight: 54)
        p.addRoundedRect(in: CGRect(x: -20, y: -46, width: 40, height: 92), cornerWidth: 20, cornerHeight: 20)
        metal(p, evenOdd: true, from: CGPoint(x: 54, y: 60), to: CGPoint(x: -54, y: -60))
    }
}
func edge(_ angle: CGFloat) {
    placed(at: angle, radius: chain) {
        metal(CGPath(roundedRect: CGRect(x: -18, y: -58, width: 36, height: 116), cornerWidth: 18, cornerHeight: 18, transform: nil),
              from: CGPoint(x: 18, y: 0), to: CGPoint(x: -18, y: 0))
    }
}
for a in [0, 0.54, -0.54] { open(a) }
for a in [0.27, -0.27, 0.81, -0.81] { edge(a) }

// Cuffs near both ends of the C, leaving its tips showing
for side in [CGFloat(1), -1] {
    placed(at: side * (gap + 0.32), radius: middle) {
        let half = (outer - inner) / 2 + 26
        metal(CGPath(roundedRect: CGRect(x: -half, y: -46, width: half * 2, height: 92), cornerWidth: 24, cornerHeight: 24, transform: nil),
              from: CGPoint(x: 0, y: 52 * side), to: CGPoint(x: 0, y: -52 * side))
        c.setFillColor(dark)
        for x in [-half + 36, half - 36] { c.fillEllipse(in: CGRect(x: x - 13, y: -13, width: 26, height: 26)) }
    }
}

let image = NSBitmapImageRep(cgImage: c.makeImage()!)
try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
