// Renders every icon through APSKIconLayer (the shipped Swift code) into an
// 8-bit coverage mask per icon, outline and filled, for icon_outline_check.rb.
// Built and run by that script (main.swift, so it may hold top-level code);
// usage: render_native OUT_DIR SIZE_PX [MODE]
//   MODE plain (default): the icon layer as an AppKit layer tree holds it (y-up);
//   flipped-host: the icon inside a geometry-flipped parent (a flipped NSView);
//   no-cutouts: a deliberately broken renderer whose filled details vanish,
//               which the check must catch.
import CoreGraphics
import Foundation
import ImageIO
import QuartzCore
import UniformTypeIdentifiers

let outDir = CommandLine.arguments[1]
let size = Int(CommandLine.arguments[2]) ?? 96
let mode = CommandLine.arguments.count > 3 ? CommandLine.arguments[3] : "plain"
let black = CGColor(gray: 0, alpha: 1)

func render(_ name: APSKIconName, filled: Bool) -> CGImage {
    let layer = APSKIconLayer(iconName: name)
    layer.frame = CGRect(x: 0, y: 0, width: size, height: size)
    layer.tintColor = black
    layer.accentColor = black
    // On a filled body the inner details are a hole; render them clear so
    // the mask matches the web, which draws them in the surface color.
    layer.onFillColor = mode == "no-cutouts" ? black : CGColor(gray: 1, alpha: 1)
    layer.isFilled = filled
    var root: CALayer = layer
    if mode == "flipped-host" {
        // render(in:) ignores the root layer's own geometryFlipped, so the
        // flipped parent sits inside a plain root, as in a view tree.
        let flippedHost = CALayer()
        flippedHost.isGeometryFlipped = true
        flippedHost.frame = layer.frame
        flippedHost.addSublayer(layer)
        let plainRoot = CALayer()
        plainRoot.frame = layer.frame
        plainRoot.addSublayer(flippedHost)
        root = plainRoot
    }
    root.layoutIfNeeded()
    layer.layoutIfNeeded()
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                            bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    // The bitmap context is y-up, like the root of an AppKit layer tree.
    root.render(in: context)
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
