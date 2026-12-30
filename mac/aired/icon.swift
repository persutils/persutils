import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGColor {
    CGColor(colorSpace: space, components: [red / 255, green / 255, blue / 255, 1])!
}

func draw(_ context: CGContext) {
    let background = CGGradient(colorsSpace: space,
                                colors: [color(40, 46, 60), color(14, 17, 24)] as CFArray,
                                locations: nil)!
    context.drawLinearGradient(background, start: CGPoint(x: 0, y: 1024), end: .zero, options: [])

    context.setFillColor(color(36, 82, 140))
    context.setStrokeColor(color(90, 190, 255))
    context.setLineWidth(62)
    context.setLineCap(.round)
    context.setLineJoin(.round)

    let aerial = [CGPoint(x: 350, y: 834), CGPoint(x: 512, y: 674), CGPoint(x: 674, y: 834)]
    context.addLines(between: aerial)
    context.strokePath()

    let screen = CGRect(x: 180, y: 224, width: 664, height: 450)
    context.addPath(CGPath(roundedRect: screen, cornerWidth: 96, cornerHeight: 96, transform: nil))
    context.drawPath(using: .fillStroke)
}

func write(pixels: Int, name: String) {
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                            bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    draw(context)
    let file = folder.appendingPathComponent(name) as CFURL
    let destination = CGImageDestinationCreateWithURL(file, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    guard CGImageDestinationFinalize(destination) else { exit(1) }
}

for points in [16, 32, 128, 256, 512] {
    write(pixels: points, name: "icon_\(points)x\(points).png")
    write(pixels: points * 2, name: "icon_\(points)x\(points)@2x.png")
}
