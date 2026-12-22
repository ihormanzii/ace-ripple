import AppKit

enum RippleMark {
    static let menuIcon: NSImage = {
        let icon = NSImage(size: NSSize(width: 21, height: 18), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.translateBy(x: 10.5, y: 9)
            context.scaleBy(x: 0.031, y: 0.031)
            draw(context, small: true)
            return true
        }
        icon.isTemplate = true
        return icon
    }()

    static func draw(_ context: CGContext, small: Bool) {
        let ink = small ? NSColor.black.cgColor : NSColor.white.cgColor
        context.setLineCap(.round)
        context.setStrokeColor(ink)
        context.setLineWidth(small ? 57 : 34)
        context.setAlpha(small ? 1 : 0.64)
        for angle: CGFloat in [0, .pi] {
            context.addArc(
                center: .zero, radius: 268, startAngle: angle - 0.68,
                endAngle: angle + 0.68, clockwise: false)
            context.strokePath()
        }
        context.translateBy(x: -9, y: 0)
        context.setAlpha(1)
        context.setFillColor(ink)
        context.move(to: CGPoint(x: -82, y: 111))
        context.addQuadCurve(to: CGPoint(x: -41, y: 135), control: CGPoint(x: -82, y: 158))
        context.addLine(to: CGPoint(x: 135, y: 25))
        context.addQuadCurve(to: CGPoint(x: 135, y: -25), control: CGPoint(x: 176, y: 0))
        context.addLine(to: CGPoint(x: -41, y: -135))
        context.addQuadCurve(to: CGPoint(x: -82, y: -111), control: CGPoint(x: -82, y: -158))
        context.closePath()
        context.fillPath()
    }
}
