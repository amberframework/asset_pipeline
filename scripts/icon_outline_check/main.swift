// Renders every icon through APSKIconLayer (the shipped Swift code) into an
// 8-bit coverage mask per icon, outline and filled, for icon_outline_check.rb.
// Built and run by that script (main.swift, so it may hold top-level code);
// usage: render_native OUT_DIR SIZE_PX
import CoreGraphics
import Foundation
import ImageIO
import QuartzCore
import UniformTypeIdentifiers

let outDir = CommandLine.arguments[1]
let size = Int(CommandLine.arguments[2]) ?? 96
let black = CGColor(gray: 0, alpha: 1)

func render(_ name: APSKIconName, filled: Bool) -> CGImage {
    let layer = APSKIconLayer(iconName: name)
    layer.frame = CGRect(x: 0, y: 0, width: size, height: size)
    layer.tintColor = black
    layer.accentColor = black
    // On a filled body the inner details are a hole; render them clear so
    // the mask matches the web, which draws them in the surface color.
    layer.onFillColor = CGColor(gray: 1, alpha: 1)
    layer.isFilled = filled
    layer.layoutIfNeeded()
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                            bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    // A bitmap context's origin is bottom-left; CALayer.render expects top-left.
    context.translateBy(x: 0, y: CGFloat(size))
    context.scaleBy(x: 1, y: -1)
    layer.render(in: context)
    return context.makeImage()!
}

func writeMask(_ image: CGImage, to path: String) {
    let width = image.width, height = image.height
    var gray = [UInt8](repeating: 0, count: width * height)
    let context = CGContext(data: &gray, width: width, height: height, bitsPerComponent: 8,
                            bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                            bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    // Coverage: 255 where ink is, 0 on the white background.
    let coverage = gray.map { 255 - $0 }
    FileManager.default.createFile(atPath: path, contents: Data(coverage))
}

func writePNG(_ image: CGImage, to path: String) {
    let url = URL(fileURLWithPath: path) as CFURL
    let destination = CGImageDestinationCreateWithURL(url, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
}

for name in APSKIconName.allCases {
    for filled in [false, true] {
        let image = render(name, filled: filled)
        let stem = "\(outDir)/\(name.rawValue)\(filled ? ".filled" : "")"
        writeMask(image, to: stem + ".mask")
        writePNG(image, to: stem + ".png")
    }
}
print("rendered \(APSKIconName.allCases.count * 2) native masks at \(size) px")
