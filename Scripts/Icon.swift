import AppKit

@main
struct Icon {
    enum RenderError: Error { case context, gradient, png }

    static func main() throws {
        for base in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let size = base * scale
                guard
                    let context = CGContext(
                        data: nil, width: size, height: size, bitsPerComponent: 8,
                        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { throw RenderError.context }
                let factor = CGFloat(size) / 1024
                context.scaleBy(x: factor, y: factor)
                let shape = CGPath(
                    roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
                    cornerWidth: 190, cornerHeight: 190, transform: nil)
                context.saveGState()
                context.setShadow(offset: CGSize(width: 0, height: -14 * factor), blur: 26 * factor)
                context.addPath(shape)
                context.fillPath()
                context.restoreGState()
                context.addPath(shape)
                context.clip()
                guard
                    let gradient = CGGradient(
                        colorSpace: CGColorSpaceCreateDeviceRGB(),
                        colorComponents: [0.205, 0.217, 0.24, 1, 0.10, 0.11, 0.13, 1, 0.052, 0.056, 0.067, 1],
                        locations: [0, 0.48, 1], count: 3)
                else { throw RenderError.gradient }
                context.drawLinearGradient(
                    gradient, start: CGPoint(x: 180, y: 925), end: CGPoint(x: 825, y: 80),
                    options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
                context.setLineWidth(5)
                context.setStrokeColor(CGColor(gray: 1, alpha: 0.13))
                context.addPath(shape)
                context.strokePath()
                context.translateBy(x: 512, y: 512)
                RippleMark.draw(context, small: false)
                let file = "builds/Ripple.iconset/icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"
                guard let image = context.makeImage(),
                    let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                else { throw RenderError.png }
                try png.write(to: URL(filePath: file))
            }
        }
    }
}
