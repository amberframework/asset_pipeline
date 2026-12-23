// AvatarPhoto — the native half of `UI::Avatar` (BUILD_PLAN C5, survey row
// 45): a round view with initials, and the photo pipeline behind it.
//
// Decoding and Apple Vision face detection never run on the main thread:
// Crystal calls `apsk_avatar_load` and `apsk_avatar_crop` from a `ui-work`
// worker, and both refuse to run on the main thread. Crystal turns the face
// into a square (`AssetPipeline::Images::FaceCrop`, the same math the web
// uses); the main thread only puts the finished image on the layer and
// fades it in.

import Foundation
import QuartzCore
import ImageIO
import Vision
#if targetEnvironment(simulator)
import CoreML
#endif

#if canImport(UIKit)
import UIKit
typealias APSKAvatarHostView = UIView
#elseif canImport(AppKit)
import AppKit
typealias APSKAvatarHostView = NSView
#endif

/// Counters the specs and the lane read.
public enum APSKAvatarPhotoStats {
    private static let lock = NSLock()
    private static var detections: Int32 = 0
    private static var refusedOnMain: Int32 = 0

    /// How many face detections have run.
    public static var detectionCount: Int32 {
        lock.lock(); defer { lock.unlock() }
        return detections
    }

    /// How many times decoding, detection or cropping was asked for on the
    /// main thread and refused.
    public static var refusedOnMainCount: Int32 {
        lock.lock(); defer { lock.unlock() }
        return refusedOnMain
    }

    static func countDetection() {
        lock.lock(); detections += 1; lock.unlock()
    }

    static func countRefusal() {
        lock.lock(); refusedOnMain += 1; lock.unlock()
    }
}

/// Decodes, detects and crops avatar photos. Every member except
/// `makeView` and `show` refuses to run on the main thread.
public enum APSKAvatarPhoto {
    /// The photo's size and its largest face, top-left origin, in pixels.
    public struct Loaded {
        public let image: CGImage
        public let faceCount: Int
        public let largestFace: CGRect?
    }

    public static let photoLayerName = "apsk.avatar.photo"
    public static let fadeAnimationKey = "apsk.avatar.fade"

    /// Decodes the photo upright, at most `maxPixels` on its longest side,
    /// and finds its faces when `detectFaces` is true. Nil when the file
    /// cannot be read or when called on the main thread.
    public static func load(path: String, maxPixels: CGFloat, detectFaces: Bool) -> Loaded? {
        guard !Thread.isMainThread else {
            APSKAvatarPhotoStats.countRefusal()
            return nil
        }
        let url = URL(fileURLWithPath: path) as CFURL
        guard let source = CGImageSourceCreateWithURL(url, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        guard detectFaces else { return Loaded(image: image, faceCount: 0, largestFace: nil) }

        APSKAvatarPhotoStats.countDetection()
        let request = VNDetectFaceRectanglesRequest()
        runOnTheCPUInTheSimulator(request)
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return Loaded(image: image, faceCount: 0, largestFace: nil)
        }
        let faces = request.results ?? []
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let largest = faces.max { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }
        let face = largest.map { observation -> CGRect in
            // Vision's box is normalized with a bottom-left origin.
            let box = observation.boundingBox
            return CGRect(x: box.minX * width, y: (1 - box.maxY) * height, width: box.width * width, height: box.height * height)
        }
        return Loaded(image: image, faceCount: faces.count, largestFace: face)
    }

    /// The Simulator has no Neural Engine or GPU inference context for
    /// Vision ("Could not create inference context"), so detection there
    /// runs on the CPU. Devices and Macs keep Vision's own choice.
    private static func runOnTheCPUInTheSimulator(_ request: VNRequest) {
        #if targetEnvironment(simulator)
        if #available(iOS 17.0, macOS 14.0, *) {
            let cpu = MLComputeDevice.allComputeDevices.first { device in
                if case .cpu = device { return true }
                return false
            }
            if let cpu {
                request.setComputeDevice(cpu, for: .main)
            }
        } else {
            request.usesCPUOnly = true
        }
        #endif
    }

    /// A square cut of `image`, top-left origin, in pixels. Nil on the main
    /// thread.
    public static func crop(_ image: CGImage, x: CGFloat, y: CGFloat, side: CGFloat) -> CGImage? {
        guard !Thread.isMainThread else {
            APSKAvatarPhotoStats.countRefusal()
            return nil
        }
        let square = CGRect(x: x.rounded(), y: y.rounded(), width: side.rounded(), height: side.rounded())
        return image.cropping(to: square.integral) ?? image
    }

    /// The round view with initials. Main thread only.
    static func makeView(diameter: CGFloat, initials: String, fill: CGColor) -> APSKAvatarHostView {
        let frame = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        let view = APSKAvatarHostView(frame: frame)
        #if canImport(AppKit) && !canImport(UIKit)
        view.wantsLayer = true
        #endif
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: diameter),
            view.heightAnchor.constraint(equalToConstant: diameter),
        ])
        guard let layer = apskBackingLayer(of: view) else { return view }
        layer.backgroundColor = fill
        layer.cornerRadius = diameter / 2
        layer.cornerCurve = .circular
        layer.masksToBounds = true

        let letters = CATextLayer()
        APSKEffectLayers.disableImplicitAnimations(on: letters)
        letters.string = initials
        letters.fontSize = (diameter * 0.4).rounded()
        #if canImport(UIKit)
        letters.font = UIFont.systemFont(ofSize: letters.fontSize, weight: .semibold)
        letters.contentsScale = UIScreen.main.scale
        #elseif canImport(AppKit)
        letters.font = NSFont.systemFont(ofSize: letters.fontSize, weight: .semibold)
        letters.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        #endif
        letters.foregroundColor = CGColor(gray: 1, alpha: 1)
        letters.alignmentMode = .center
        let lineHeight = letters.fontSize * 1.2
        letters.frame = CGRect(x: 0, y: (diameter - lineHeight) / 2, width: diameter, height: lineHeight)
        layer.addSublayer(letters)

        let photo = CALayer()
        APSKEffectLayers.disableImplicitAnimations(on: photo)
        photo.name = photoLayerName
        photo.frame = frame
        photo.contentsGravity = .resizeAspectFill
        photo.opacity = 0
        layer.addSublayer(photo)
        return view
    }

    /// Puts `image` on the avatar and fades it in. Main thread only.
    static func show(_ image: CGImage, on view: APSKAvatarHostView, fadeDuration: CFTimeInterval,
                     timing: CAMediaTimingFunction, reducedDuration: CFTimeInterval) {
        guard let photo = apskBackingLayer(of: view)?.sublayers?.first(where: { $0.name == photoLayerName }) else { return }
        photo.contents = image
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.0
        fade.toValue = 1.0
        if APSKEffectEnvironment.isReduceMotionOn {
            fade.duration = reducedDuration
            fade.timingFunction = CAMediaTimingFunction(name: .linear)
        } else {
            fade.duration = fadeDuration
            fade.timingFunction = timing
        }
        photo.opacity = 1
        photo.add(fade, forKey: fadeAnimationKey)
    }

    /// Whether the avatar shows a photo.
    static func showsPhoto(_ view: APSKAvatarHostView) -> Bool {
        guard let photo = apskBackingLayer(of: view)?.sublayers?.first(where: { $0.name == photoLayerName }) else { return false }
        return photo.contents != nil && photo.opacity == 1
    }
}

/// The layer behind a view: always there on UIKit, there once a view wants a
/// layer on AppKit.
func apskBackingLayer(of view: APSKAvatarHostView) -> CALayer? {
    view.layer
}

// MARK: - @_cdecl entry points

/// The round avatar view (+1 retained). Main thread only.
@_cdecl("apsk_avatar_make")
public func apskAvatarMake(_ diameter: Double, _ cInitials: UnsafePointer<CChar>,
                           _ r: Double, _ g: Double, _ b: Double, _ a: Double) -> UnsafeMutableRawPointer {
    let fill = CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [r, g, b, a])!
    let view = APSKAvatarPhoto.makeView(diameter: CGFloat(diameter), initials: String(cString: cInitials), fill: fill)
    return Unmanaged.passRetained(view).toOpaque()
}

/// Decodes the photo and, when asked, finds its faces. Writes the image
/// size and the largest face to `outNumbers` (6 values) and the image (+1)
/// to `outImage`. Returns the face count, -1 when unreadable, -2 when called
/// on the main thread.
@_cdecl("apsk_avatar_load")
public func apskAvatarLoad(_ cPath: UnsafePointer<CChar>, _ maxPixels: Double, _ detectFaces: Int32,
                           _ outNumbers: UnsafeMutablePointer<Double>,
                           _ outImage: UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32 {
    outImage.pointee = nil
    if Thread.isMainThread {
        APSKAvatarPhotoStats.countRefusal()
        return -2
    }
    guard let loaded = APSKAvatarPhoto.load(path: String(cString: cPath), maxPixels: CGFloat(maxPixels), detectFaces: detectFaces == 1) else {
        return -1
    }
    outNumbers[0] = Double(loaded.image.width)
    outNumbers[1] = Double(loaded.image.height)
    let face = loaded.largestFace ?? .zero
    outNumbers[2] = Double(face.minX)
    outNumbers[3] = Double(face.minY)
    outNumbers[4] = Double(face.width)
    outNumbers[5] = Double(face.height)
    outImage.pointee = Unmanaged.passRetained(loaded.image).toOpaque()
    return Int32(loaded.faceCount)
}

/// A square cut of `imagePointer` (+1); releases `imagePointer`. NULL on the
/// main thread, where it releases nothing.
@_cdecl("apsk_avatar_crop")
public func apskAvatarCrop(_ imagePointer: UnsafeMutableRawPointer, _ x: Double, _ y: Double, _ side: Double) -> UnsafeMutableRawPointer? {
    if Thread.isMainThread {
        APSKAvatarPhotoStats.countRefusal()
        return nil
    }
    let image = Unmanaged<CGImage>.fromOpaque(imagePointer).takeRetainedValue()
    guard let cropped = APSKAvatarPhoto.crop(image, x: CGFloat(x), y: CGFloat(y), side: CGFloat(side)) else { return nil }
    return Unmanaged.passRetained(cropped).toOpaque()
}

/// Puts the image (+1, consumed) on the avatar view and fades it in. Main
/// thread only.
@_cdecl("apsk_avatar_show")
public func apskAvatarShow(_ viewPointer: UnsafeMutableRawPointer, _ imagePointer: UnsafeMutableRawPointer,
                           _ fadeSeconds: Double, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double,
                           _ reducedSeconds: Double) {
    let image = Unmanaged<CGImage>.fromOpaque(imagePointer).takeRetainedValue()
    let view = Unmanaged<APSKAvatarHostView>.fromOpaque(viewPointer).takeUnretainedValue()
    APSKAvatarPhoto.show(image, on: view, fadeDuration: fadeSeconds,
                         timing: CAMediaTimingFunction(controlPoints: Float(x1), Float(y1), Float(x2), Float(y2)),
                         reducedDuration: reducedSeconds)
}

/// Releases an image the pipeline handed out.
@_cdecl("apsk_avatar_release_image")
public func apskAvatarReleaseImage(_ imagePointer: UnsafeMutableRawPointer) {
    Unmanaged<CGImage>.fromOpaque(imagePointer).release()
}

@_cdecl("apsk_avatar_detection_count")
public func apskAvatarDetectionCount() -> Int32 {
    APSKAvatarPhotoStats.detectionCount
}

@_cdecl("apsk_avatar_refused_on_main_count")
public func apskAvatarRefusedOnMainCount() -> Int32 {
    APSKAvatarPhotoStats.refusedOnMainCount
}

/// 1 once the avatar view shows a photo. Main thread only.
@_cdecl("apsk_avatar_shows_photo")
public func apskAvatarShowsPhoto(_ viewPointer: UnsafeMutableRawPointer) -> Int32 {
    let view = Unmanaged<APSKAvatarHostView>.fromOpaque(viewPointer).takeUnretainedValue()
    return APSKAvatarPhoto.showsPhoto(view) ? 1 : 0
}
