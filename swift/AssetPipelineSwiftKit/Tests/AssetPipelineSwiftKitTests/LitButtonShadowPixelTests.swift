// LitButtonShadowPixelTests — the lit button's pre-rendered inner shadow
// (survey row 36) looks the same as the live layer shadow it replaced.
//
// Windowless: Core Animation's own renderer (`CARenderer`, the renderer the
// window server uses) draws the pressed button into a Metal texture twice,
// once with the cached shadow image and once with the shadow the inset layer
// used to cast itself (black, 27 %, radius 2, 2 pt down), and the two are
// compared pixel by pixel. The probe's own capture path (`renderInContext`)
// is compared at 1x as well.

#if os(macOS)
import XCTest
import QuartzCore
import Metal
@testable import AssetPipelineSwiftKit

/// A control that hands its whole bounds to the effect as its surface.
private final class FakeSurfaceHost: NSObject, CALayerDelegate, APSKEffectSurfaceHost {
    var effectSurfaceFrame: CGRect
    var onEffectSurfaceChange: (() -> Void)?
    init(frame: CGRect) { effectSurfaceFrame = frame }
    func effectDidTakeSurface(foreground: CGColor) {}
    func effectDidReleaseSurface() {}
}

final class LitButtonShadowPixelTests: XCTestCase {
    private let size = CGSize(width: 120, height: 32)

    override func tearDown() {
        APSKEffectEnvironment.reduceMotionOverride = nil
        super.tearDown()
    }

    private func litTiming() -> APSKLitButton.Timing {
        APSKLitButton.Timing(pressInResponse: 0.15, pressInDampingFraction: 0.86, releaseResponse: 0.30,
                             releaseDampingFraction: 0.85, releaseFadeSeconds: 0.15,
                             releaseFadeCurve: CAMediaTimingFunction(controlPoints: 0, 0, 0.58, 1),
                             reducedMotionSeconds: 0.1)
    }

    /// A pressed lit button on a host layer, under a root that scales points
    /// to `scale` pixels. Reduce Motion keeps the surface still (no sink).
    private func pressedButton(scale: CGFloat, flipped: Bool, delegate: FakeSurfaceHost)
        -> (root: CALayer, lit: APSKLitButton, host: CALayer) {
        APSKEffectEnvironment.reduceMotionOverride = true
        let root = CALayer()
        root.frame = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
        let host = CALayer()
        host.bounds = CGRect(origin: .zero, size: size)
        host.anchorPoint = .zero
        host.position = .zero
        host.transform = CATransform3DMakeScale(scale, scale, 1)
        host.isGeometryFlipped = flipped
        host.contentsScale = scale
        host.delegate = delegate
        root.addSublayer(host)
        let lit = APSKLitButton(color: CGColor(srgbRed: 0.36, green: 0.36, blue: 0.94, alpha: 1),
                                cornerRadius: 10, timing: litTiming())
        lit.attach(to: host)
        lit.apply(state: .pressed)
        return (root, lit, host)
    }

    /// Puts back the live shadow the inset layer cast before the image.
    private func useLiveShadow(_ lit: APSKLitButton, on host: CALayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        lit.insetShadow.isHidden = true
        lit.inset.shadowColor = CGColor(gray: 0, alpha: 1)
        lit.inset.shadowOpacity = 0.27
        lit.inset.shadowRadius = 2
        lit.inset.shadowOffset = CGSize(width: 0, height: APSKEffectGeometry.down(2, in: host))
        CATransaction.commit()
    }

    private func renderWithCoreAnimation(_ root: CALayer, device: MTLDevice, queue: MTLCommandQueue) -> [UInt8] {
        let width = Int(root.bounds.width), height = Int(root.bounds.height)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { return [] }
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

    private func renderInContext(_ layer: CALayer) -> [UInt8] {
        let width = Int(size.width), height = Int(size.height)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        layer.render(in: context)
        guard let data = context.data else { return [] }
        return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
    }

    /// The largest per-channel difference, and how many channels differ by
    /// more than one level.
    private func compare(_ a: [UInt8], _ b: [UInt8]) -> (largest: Int, overOne: Int) {
        var largest = 0, overOne = 0
        for index in 0..<min(a.count, b.count) {
            let difference = abs(Int(a[index]) - Int(b[index]))
            largest = max(largest, difference)
            if difference > 1 { overOne += 1 }
        }
        return (largest, overOne)
    }

    func testTheCachedInnerShadowLooksLikeTheLayerShadowOnScreen() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw XCTSkip("no Metal device for Core Animation's renderer")
        }
        for scale in [CGFloat(2), 3, 1] {
            for flipped in [false, true] {
                let delegate = FakeSurfaceHost(frame: CGRect(origin: .zero, size: size))
                let (root, lit, host) = pressedButton(scale: scale, flipped: flipped, delegate: delegate)
                XCTAssertTrue(lit.drawsSurface)
                XCTAssertNotNil(lit.insetShadow.contents, "the pressed look shows the cached shadow image")
                XCTAssertEqual(lit.inset.shadowOpacity, 0, "the inset casts no live shadow")
                let baked = renderWithCoreAnimation(root, device: device, queue: queue)
                useLiveShadow(lit, on: host)
                let live = renderWithCoreAnimation(root, device: device, queue: queue)
                XCTAssertFalse(baked.isEmpty)
                XCTAssertEqual(baked.count, live.count)
                let (largest, overOne) = compare(baked, live)
                let label = "scale \(scale), flipped \(flipped): largest \(largest), over one level \(overOne)"
                print("LitButtonShadowPixelTests", label)
                if scale == 2 {
                    XCTAssertLessThanOrEqual(largest, 1, label)
                } else {
                    // At 1x and 3x, Core Animation masks the ring and its shadow
                    // to the rounded corners in one pass, the image and the ring
                    // in two: a few corner-edge pixels land two levels apart.
                    XCTAssertLessThanOrEqual(largest, 2, label)
                    XCTAssertLessThanOrEqual(overOne, 64, label)
                }
                lit.detach()
            }
        }
    }

    func testTheCachedInnerShadowMatchesTheProbesCaptureAtOneX() {
        for flipped in [false, true] {
            let delegate = FakeSurfaceHost(frame: CGRect(origin: .zero, size: size))
            let (_, lit, host) = pressedButton(scale: 1, flipped: flipped, delegate: delegate)
            host.transform = CATransform3DIdentity
            let baked = renderInContext(host)
            useLiveShadow(lit, on: host)
            let live = renderInContext(host)
            XCTAssertFalse(baked.isEmpty)
            let (largest, overOne) = compare(baked, live)
            let label = "flipped \(flipped): largest \(largest), over one level \(overOne)"
            print("LitButtonShadowPixelTests renderInContext", label)
            XCTAssertLessThanOrEqual(largest, 2, label)
            XCTAssertLessThanOrEqual(overOne, 64, label)
            lit.detach()
        }
    }

    func testTheShadowImageIsCachedPerSizeRadiusAndScale() {
        APSKLitButton.insetShadowCache = [:]
        let first = APSKLitButton.insetShadowImage(size: size, radius: 10, scale: 2)
        let again = APSKLitButton.insetShadowImage(size: size, radius: 10, scale: 2)
        XCTAssertNotNil(first)
        XCTAssertTrue(first === again, "the same size, radius and scale reuse one image")
        XCTAssertEqual(first?.width, 240)
        XCTAssertEqual(first?.height, 64)
        let otherScale = APSKLitButton.insetShadowImage(size: size, radius: 10, scale: 1)
        XCTAssertFalse(first === otherScale)
        XCTAssertEqual(APSKLitButton.insetShadowCache.count, 2)
    }
}
#endif
