// Draws the EyeBreak app icon (an eye on a teal rounded square). To regenerate Resources/AppIcon.icns:
//   swiftc scripts/make-icon.swift -o /tmp/make-icon && /tmp/make-icon /tmp/AppIcon.iconset
//   iconutil -c icns /tmp/AppIcon.iconset -o Resources/AppIcon.icns
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func render(size px: Int) -> CGImage {
    let s = CGFloat(px) / 1024   // draw in a 1024-point space
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: s, y: s)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!

    // Rounded square, macOS icon grid: 824×824 body centred in 1024 with ~185 corner radius.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bodyPath = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    ctx.saveGState()   // soft drop shadow under the tile
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.30))
    ctx.addPath(bodyPath); ctx.setFillColor(rgb(0x1E6F86)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()   // vertical teal gradient
    ctx.addPath(bodyPath); ctx.clip()
    let bg = CGGradient(colorsSpace: space, colors: [rgb(0x5CC6B5), rgb(0x1C6A8C)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    ctx.restoreGState()

    // Almond eye shape.
    let cx: CGFloat = 512, cy: CGFloat = 512, half: CGFloat = 300, lift: CGFloat = 250
    let eye = CGMutablePath()
    eye.move(to: CGPoint(x: cx - half, y: cy))
    eye.addQuadCurve(to: CGPoint(x: cx + half, y: cy), control: CGPoint(x: cx, y: cy + lift * 2))
    eye.addQuadCurve(to: CGPoint(x: cx - half, y: cy), control: CGPoint(x: cx, y: cy - lift * 2))
    eye.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 20, color: rgb(0x0B3A4A, 0.35))
    ctx.addPath(eye); ctx.setFillColor(rgb(0xFFFFFF)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()   // iris, pupil and highlight, clipped to the eye
    ctx.addPath(eye); ctx.clip()
    let iris = CGRect(x: cx - 150, y: cy - 150, width: 300, height: 300)
    ctx.addEllipse(in: iris); ctx.clip()
    let irisGrad = CGGradient(colorsSpace: space, colors: [rgb(0x2FA38F), rgb(0x134E63)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(irisGrad, startCenter: CGPoint(x: cx, y: cy), startRadius: 20,
                           endCenter: CGPoint(x: cx, y: cy), endRadius: 150, options: [])
    ctx.resetClip()
    ctx.setFillColor(rgb(0x0B1F2A))
    ctx.fillEllipse(in: CGRect(x: cx - 68, y: cy - 68, width: 136, height: 136))
    ctx.setFillColor(rgb(0xFFFFFF, 0.92))
    ctx.fillEllipse(in: CGRect(x: cx + 22, y: cy + 30, width: 56, height: 56))
    ctx.restoreGState()

    return ctx.makeImage()!
}

let out = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        let dest = CGImageDestinationCreateWithURL(out.appendingPathComponent(name) as CFURL,
                                                   UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, render(size: base * scale), nil)
        CGImageDestinationFinalize(dest)
    }
}
