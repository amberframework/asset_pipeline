import AppKit
import AVFoundation

// Screen Recording permission is unnecessary. Capture only this process's
// NSWindow, using an actual presentation timestamp for each native redraw.
@MainActor
private final class Recorder {
    let width = 900
    let height = 640
    let writer: AVAssetWriter
    let input: AVAssetWriterInput
    let output: AVAssetWriterInputPixelBufferAdaptor
    let window: NSWindow
    let caption = NSTextField(labelWithString: "")
    var scene: NSView?

    init(url: URL) throws {
        _ = NSApplication.shared
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: height),
                          styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        writer = try AVAssetWriter(url: url, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
        input.expectsMediaDataInRealTime = true
        output = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        writer.add(input)
        caption.frame = NSRect(x: 0, y: 0, width: width, height: 32)
        caption.font = .systemFont(ofSize: 15, weight: .semibold)
        caption.alignment = .center
        window.contentView?.addSubview(caption)
    }

    func show(_ beat: Story.Beat, render: @convention(c) (UnsafePointer<CChar>) -> UnsafeMutableRawPointer) {
        scene?.removeFromSuperview()
        window.appearance = NSAppearance(named: beat.dark ? .darkAqua : .aqua)
        caption.stringValue = beat.caption
        let view = Unmanaged<NSView>.fromOpaque(beat.slug.withCString(render)).takeUnretainedValue()
        view.frame = NSRect(x: 0, y: 40, width: width, height: height - 40)
        view.translatesAutoresizingMaskIntoConstraints = true
        window.contentView?.addSubview(view)
        scene = view
        window.contentView?.layoutSubtreeIfNeeded()
    }

    func append(time: Double) -> Bool {
        guard let root = window.contentView, let pool = output.pixelBufferPool else { return false }
        var raw: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &raw) == kCVReturnSuccess,
              let buffer = raw else { return false }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height,
                                 bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                 space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format),
              let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { return false }
        root.cacheDisplay(in: root.bounds, to: bitmap)
        window.effectiveAppearance.performAsCurrentDrawingAppearance {
            ctx.setFillColor(NSColor.windowBackgroundColor.cgColor)
            ctx.fill(root.bounds)
        }
        guard let image = bitmap.cgImage else { return false }
        ctx.draw(image, in: root.bounds)
        return output.append(buffer, withPresentationTime: CMTime(seconds: time, preferredTimescale: 60000))
    }
}

@_cdecl("record_demo")
@MainActor func recordDemo(_ epoch: Double, _ file: UnsafePointer<CChar>,
                          _ render: @convention(c) (UnsafePointer<CChar>) -> UnsafeMutableRawPointer) -> Bool {
    do {
        let recorder = try Recorder(url: URL(fileURLWithPath: String(cString: file)))
        guard recorder.writer.startWriting() else {
            print(recorder.writer.error?.localizedDescription ?? "Cannot start encoder")
            return false
        }
        recorder.writer.startSession(atSourceTime: .zero)
        recorder.show(Story.beats[0], render: render)
        let start = Date(timeIntervalSince1970: epoch)
        RunLoop.main.run(until: start)
        var previous: Story.Beat?
        var frames = 0
        while let beat = Story.beat(at: Date().timeIntervalSince(start)) {
            let now = Date().timeIntervalSince(start)
            if beat != previous {
                if previous != nil { recorder.show(beat, render: render) }
                previous = beat
                print(now, beat.slug, beat.dark)
            }
            if recorder.input.isReadyForMoreMediaData {
                guard autoreleasepool(invoking: { recorder.append(time: frames == 0 ? 0 : now) }) else { return false }
                frames += 1
            }
            RunLoop.main.run(until: start.addingTimeInterval(now + 1.0 / 30))
        }
        recorder.input.markAsFinished()
        recorder.writer.endSession(atSourceTime: CMTime(seconds: Story.duration, preferredTimescale: 60000))
        let done = DispatchSemaphore(value: 0)
        recorder.writer.finishWriting { done.signal() }
        _ = done.wait(timeout: .now() + 15)
        recorder.window.close()
        print("frames", frames)
        return recorder.writer.status == .completed && frames > 0
    } catch {
        print(error.localizedDescription)
        return false
    }
}
