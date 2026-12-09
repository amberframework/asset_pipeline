// SurfaceStylePixelTests — a drop shadow is cut out under a translucent
// surface, as a CSS box-shadow is.
//
// Windowless: Core Animation's own renderer (`CARenderer`) draws a
// translucent card on a striped background into a Metal texture. Inside the
// card every pixel must be the stripe under it tinted by the fill alone, with
// no shadow added; just below the card the shadow must darken the stripes.
// With APSK_SURFACE_REFERENCE_DIR set, the frame is also written there as
// `translucent_card_on_stripes.png`, the reference image for review.

#if os(macOS)
import XCTest
import QuartzCore
import Metal
import ImageIO
import UniformTypeIdentifiers
import AppKit
@testable import AssetPipelineSwiftKit

final class SurfaceStylePixelTests: XCTestCase {
    private let canvas = CGSize(width: 240, height: 140)
    private let card = CGRect(x: 40, y: 30, width: 160, height: 80)
    private let stripeWidth: CGFloat = 20

    /// Light and dark vertical stripes with a card on top. The root is
    /// y-down, so a positive y offset is down in the image too.
    private func scene(fillAlpha: CGFloat) -> (root: CALayer, style: APSKSurfaceStyle) {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: canvas)
        root.isGeometryFlipped = true
        root.backgroundColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        var x: CGFloat = 0
        while x < canvas.width {
            let stripe = CALayer()
            stripe.frame = CGRect(x: x, y: 0, width: stripeWidth, height: canvas.height)
            stripe.backgroundColor = CGColor(srgbRed: 0.2, green: 0.4, blue: 0.8, alpha: 1)
            root.addSublayer(stripe)
            x += stripeWidth * 2
        }
        let host = CALayer()
        host.frame = card
        host.cornerRadius = 12
        root.addSublayer(host)
        let style = APSKSurfaceStyle.style(on: host, creating: true)!
        style.setFill(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: fillAlpha))
        style.addDropShadow(.init(color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.6),
                                  offset: CGSize(width: 0, height: 6), radius: 6))
        return (root, style)
    }

    private func render(_ root: CALayer) throws -> [UInt8] {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw XCTSkip("no Metal device")
        }
        let width = Int(canvas.width), height = Int(canvas.height)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw XCTSkip("no texture") }
        let renderer = CARenderer(mtlTexture: texture, options: [
            kCARendererMetalCommandQueue as String: queue,
            kCARendererColorSpace as String: CGColorSpace(name: CGColorSpace.sRGB)!,
        ])
        renderer.layer = root
        renderer.bounds = root.bounds
        CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        let wait = queue.makeCommandBuffer()
        wait?.commit()
        wait?.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return bytes
    }

    /// Blue, green, red at an image point. Row 0 is whichever edge the
    /// renderer wrote first; `rowOfCardTop` finds which way up the frame is.
    private func pixel(_ bytes: [UInt8], x: Int, row: Int) -> [Int] {
        let index = (row * Int(canvas.width) + x) * 4
        return [Int(bytes[index]), Int(bytes[index + 1]), Int(bytes[index + 2])]
    }

    private func writeReference(_ bytes: [UInt8], name: String) {
        guard let directory = ProcessInfo.processInfo.environment["APSK_SURFACE_REFERENCE_DIR"] else { return }
        var copy = bytes
        let width = Int(canvas.width), height = Int(canvas.height)
        guard let context = CGContext(data: &copy, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let image = context.makeImage() else { return }
        let url = URL(fileURLWithPath: directory).appendingPathComponent(name)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationFinalize(destination)
    }

    func testATranslucentCardShowsItsBackgroundWithNoShadowUnderIt() throws {
        let withShadow = scene(fillAlpha: 0.5)
        let shadowed = try render(withShadow.root)
        writeReference(shadowed, name: "translucent_card_on_stripes.png")

        // The same card with its shadow layer hidden: what the inside must look like.
        let plain = scene(fillAlpha: 0.5)
        plain.style.listOfDropShadows[0].layer.isHidden = true
        let unshadowed = try render(plain.root)

        XCTAssertNotNil(withShadow.style.listOfDropShadows[0].layer.mask)
        // Inside the card, away from its rounded corners: identical with and
        // without the shadow, on a dark stripe and on a light one.
        for row in stride(from: Int(card.minY) + 14, to: Int(card.maxY) - 14, by: 6) {
            for x in [Int(card.minX) + 10, Int(card.minX) + 30, Int(card.midX), Int(card.maxX) - 30] {
                let inside = pixel(shadowed, x: x, row: row), expected = pixel(unshadowed, x: x, row: row)
                for channel in 0..<3 {
                    XCTAssertEqual(inside[channel], expected[channel], accuracy: 1, "x \(x) row \(row)")
                }
            }
        }
        // Outside the card the shadow shows on one side (6 points down on
        // screen): the frame differs from the unshadowed one just past an edge.
        let x = Int(card.midX) + 10
        let above = pixel(shadowed, x: x, row: Int(card.minY) - 4), aboveExpected = pixel(unshadowed, x: x, row: Int(card.minY) - 4)
        let below = pixel(shadowed, x: x, row: Int(card.maxY) + 4), belowExpected = pixel(unshadowed, x: x, row: Int(card.maxY) + 4)
        let darkening = max(aboveExpected[1] - above[1], belowExpected[1] - below[1])
        XCTAssertGreaterThan(darkening, 20, "the shadow shows outside the card")
    }

    func testAnInnerShadowShadesTheEdgeItIsOffsetFromAndLeavesTheMiddle() throws {
        let root = CALayer()
        root.frame = CGRect(origin: .zero, size: canvas)
        root.isGeometryFlipped = true
        root.backgroundColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        let host = CALayer()
        host.frame = card
        host.cornerRadius = 12
        root.addSublayer(host)
        let style = APSKSurfaceStyle.style(on: host, creating: true)!
        style.setFill(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        // A positive y offset shades the top edge, as a CSS inset shadow does.
        style.addInnerShadow(.init(color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.8),
                                   offset: CGSize(width: 0, height: 4), radius: 2))
        let frame = try render(root)
        let x = Int(card.midX)
        // Find which way up the frame is: the top edge is the shaded one.
        let nearMinY = pixel(frame, x: x, row: Int(card.minY) + 1)
        let nearMaxY = pixel(frame, x: x, row: Int(card.maxY) - 2)
        let middle = pixel(frame, x: x, row: Int(card.midY))
        XCTAssertEqual(middle, [255, 255, 255], "the middle of the card is untouched")
        let darkest = min(nearMinY[1], nearMaxY[1])
        let lightest = max(nearMinY[1], nearMaxY[1])
        XCTAssertLessThan(darkest, 200, "one edge is shaded")
        XCTAssertGreaterThan(lightest, 240, "the other edge is not")
        // Outside the card nothing is drawn.
        XCTAssertEqual(pixel(frame, x: x, row: Int(card.minY) - 6), [255, 255, 255])
        XCTAssertEqual(pixel(frame, x: x, row: Int(card.maxY) + 6), [255, 255, 255])
    }

    /// A label's text stays on top of its surface: the label mounts in a
    /// backing view that holds the surface layers, so the text field's own
    /// layer (where it draws its text) is above them.
    func testALabelOnABackingViewDrawsItsTextOverTheFill() throws {
        let field = NSTextField(labelWithString: "MMMMMMMM")
        field.font = NSFont.systemFont(ofSize: 28, weight: .black)
        field.textColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)
        field.wantsLayer = true
        let backing = Unmanaged<NSView>.fromOpaque(
            apskSurfaceHostForView(Unmanaged.passRetained(field).toOpaque())).takeRetainedValue()
        XCTAssertTrue(backing is APSKSurfaceBackingView)
        backing.frame = CGRect(origin: .zero, size: canvas)
        backing.layoutSubtreeIfNeeded()
        let layer = try XCTUnwrap(backing.layer)
        let style = APSKSurfaceStyle.style(on: layer, creating: true)!
        style.setFill(CGColor(srgbRed: 1, green: 0.9, blue: 0.5, alpha: 1))
        field.layer?.setNeedsDisplay()
        field.layer?.displayIfNeeded()
        guard field.layer?.contents != nil else { throw XCTSkip("the text field drew nothing without a window") }
        let frame = try render(layer)
        var inked = 0
        for row in stride(from: 0, to: Int(canvas.height), by: 2) {
            for x in stride(from: 0, to: Int(canvas.width), by: 2) where pixel(frame, x: x, row: row)[1] < 80 {
                inked += 1
            }
        }
        XCTAssertGreaterThan(inked, 20, "the label's text shows over the fill")
    }

    func testAnOpaqueCardTakesNoMaskAndHidesTheShadowUnderIt() throws {
        let opaque = scene(fillAlpha: 1)
        XCTAssertNil(opaque.style.listOfDropShadows[0].layer.mask)
        let frame = try render(opaque.root)
        let center = pixel(frame, x: Int(card.midX), row: Int(card.midY))
        XCTAssertEqual(center, [255, 255, 255])
    }
}
#endif
