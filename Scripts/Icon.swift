import AppKit

@main
struct Icon {
    static func main() throws {
        for base in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let size = base * scale
                let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                let factor = CGFloat(size) / 1024
                c.scaleBy(x: factor, y: factor)
                let shape = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                                   cornerWidth: 190, cornerHeight: 190, transform: nil)
                c.saveGState()
                c.setShadow(offset: CGSize(width: 0, height: -14 * factor), blur: 26 * factor)
                c.addPath(shape)
                c.fillPath()
                c.restoreGState()
                c.addPath(shape)
                c.clip()
                let gradient = CGGradient(colorSpace: CGColorSpaceCreateDeviceRGB(),
                    colorComponents: [0.205, 0.217, 0.24, 1, 0.10, 0.11, 0.13, 1, 0.052, 0.056, 0.067, 1],
                    locations: [0,0.48,1], count: 3)!
                c.drawLinearGradient(gradient, start: CGPoint(x: 180,y: 925), end: CGPoint(x: 825,y: 80),
                                     options: [.drawsAfterEndLocation,.drawsBeforeStartLocation])
                c.setLineWidth(5)
                c.setStrokeColor(CGColor(gray: 1, alpha: 0.13))
                c.addPath(shape)
                c.strokePath()
                c.translateBy(x: 512, y: 512)
                RippleMark.draw(c, small: false)
                let file = "builds/Ripple.iconset/icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"
                let bitmap = NSBitmapImageRep(cgImage: c.makeImage()!)
                try bitmap.representation(using: .png, properties: [:])!.write(to: URL(filePath: file))
            }
        }
    }
}
