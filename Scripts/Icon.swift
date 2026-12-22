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
                    colorComponents: [0.06,0.83,0.98,1, 0.11,0.35,0.97,1, 0.47,0.13,0.91,1],
                    locations: [0,0.48,1], count: 3)!
                c.drawLinearGradient(gradient, start: CGPoint(x: 180,y: 925), end: CGPoint(x: 825,y: 80),
                                     options: [.drawsAfterEndLocation,.drawsBeforeStartLocation])
                c.translateBy(x: 512, y: 512)
                RippleMark.draw(c, small: false)
                let file = "builds/Ripple.iconset/icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"
                let bitmap = NSBitmapImageRep(cgImage: c.makeImage()!)
                try bitmap.representation(using: .png, properties: [:])!.write(to: URL(filePath: file))
            }
        }
    }
}
