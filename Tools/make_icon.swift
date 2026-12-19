import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let colors = [CGColor(red: 0.07, green: 0.15, blue: 0.29, alpha: 1),
              CGColor(red: 0.11, green: 0.34, blue: 0.47, alpha: 1)] as CFArray
let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0, 1])!
context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: size, y: size), options: [])

context.translateBy(x: 0, y: CGFloat(size))
context.scaleBy(x: 1, y: -1)
let heart = CGMutablePath()
heart.move(to: CGPoint(x: 512, y: 728))
heart.addCurve(to: CGPoint(x: 261, y: 413), control1: CGPoint(x: 319, y: 614),
               control2: CGPoint(x: 261, y: 499))
heart.addCurve(to: CGPoint(x: 512, y: 352), control1: CGPoint(x: 261, y: 271),
               control2: CGPoint(x: 426, y: 239))
heart.addCurve(to: CGPoint(x: 763, y: 413), control1: CGPoint(x: 598, y: 239),
               control2: CGPoint(x: 763, y: 271))
heart.addCurve(to: CGPoint(x: 512, y: 728), control1: CGPoint(x: 763, y: 499),
               control2: CGPoint(x: 705, y: 614))
heart.closeSubpath()
context.setFillColor(red: 0.68, green: 0.93, blue: 0.87, alpha: 1)
context.addPath(heart)
context.fillPath()

context.setStrokeColor(red: 0.12, green: 0.32, blue: 0.42, alpha: 1)
context.setLineWidth(28)
context.setLineCap(.round)
context.setLineJoin(.round)
context.addLines(between: [CGPoint(x: 365, y: 487), CGPoint(x: 436, y: 487), CGPoint(x: 479, y: 428),
                           CGPoint(x: 532, y: 548), CGPoint(x: 580, y: 487), CGPoint(x: 660, y: 487)])
context.strokePath()

let url = URL(fileURLWithPath: "SilentHelp/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, context.makeImage()!, nil)
precondition(CGImageDestinationFinalize(destination))
