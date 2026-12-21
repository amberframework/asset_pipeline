import AVFoundation
import AppKit
import ScreenCaptureKit

// Only the requested application windows enter the streams. Both tracks
// share the same host-clock epoch as the native story and retain real PTS.
final class Track: NSObject, SCStreamOutput, SCStreamDelegate {
    let queue = DispatchQueue(label: "PetTracker.window")
    let writer: AVAssetWriter
    let input: AVAssetWriterInput
    let adaptor: AVAssetWriterInputPixelBufferAdaptor
    let directory: URL, key: String
    var stream: SCStream!
    var stamps = [Double]()
    var error: Error?
    var last: CVPixelBuffer?
    var epoch = Double.infinity

    init(_ window: SCWindow, _ name: String, _ folder: URL) throws {
        key = name
        directory = folder
        let config = SCStreamConfiguration()
        config.width = Int(window.frame.width) / 2 * 2
        config.height = Int(window.frame.height) / 2 * 2
        config.ignoreShadowsSingleWindow = true
        config.showsCursor = false // The story paints the pointer in the window.
        config.minimumFrameInterval = CMTime(value: 1, timescale: 90)
        config.queueDepth = 6
        config.pixelFormat = kCVPixelFormatType_32BGRA
        writer = try AVAssetWriter(url: folder.appendingPathComponent(name + ".mp4"), fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: config.width,
            AVVideoHeightKey: config.height, AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: name == "mac" ? 12_000_000 : 6_000_000,
                AVVideoAllowFrameReorderingKey: false,
            ],
        ])
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        super.init()
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CaptureFailure.encoding }
        writer.startSession(atSourceTime: .zero)
        stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: window),
                          configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let pixel = buffer.imageBuffer,
            let entries = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]], let status = entries.first?[.status] as? Int,
            status == SCFrameStatus.complete.rawValue else { return }
        let elapsed = buffer.presentationTimeStamp.seconds - epoch
        guard elapsed >= 0 else { last = pixel; return }
        guard elapsed < 30 else { return }
        if stamps.isEmpty, let still = last { append(still, 0) }
        last = nil
        append(pixel, elapsed)
    }

    func append(_ pixel: CVPixelBuffer, _ time: Double) {
        guard input.isReadyForMoreMediaData, time > (stamps.last ?? -1) else { return }
        if adaptor.append(pixel, withPresentationTime: CMTime(seconds: time, preferredTimescale: 60000)) {
            stamps.append(time)
        } else { error = writer.error ?? CaptureFailure.encoding }
    }

    func finish() async throws {
        // The Mac app terminates when its own clock reaches 30 seconds.
        try? await stream.stopCapture()
        queue.sync {
            writer.endSession(atSourceTime: CMTime(seconds: 30, preferredTimescale: 60000))
            input.markAsFinished()
        }
        await writer.finishWriting()
        if let error { throw error }
        guard writer.status == .completed, stamps.count > 1 else { throw CaptureFailure.encoding }
        let csv = stamps.map { String($0) }.joined(separator: "\n")
        try Data(csv.utf8).write(to: directory.appendingPathComponent(key + "-samples.csv"))
        print("\(key) \(stamps.count) captured frames through \(stamps.last ?? 0) s")
    }
}

enum CaptureFailure: Error { case window, encoding, start }

@main struct RecordWindows {
    static func main() async throws {
        _ = NSApplication.shared
        let args = CommandLine.arguments
        let folder = URL(fileURLWithPath: args[1])
        let windows = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true).windows
        let mac = windows.filter { $0.owningApplication?.processID == Int32(args[2]) && $0.title == "Pet Tracker" }
        let phone = windows.filter {
            $0.owningApplication?.bundleIdentifier == "com.apple.iphonesimulator" && $0.title == args[3]
        }
        guard mac.count == 1, phone.count == 1 else { throw CaptureFailure.window }
        let tracks = [try Track(mac[0], "mac", folder), try Track(phone[0], "iphone", folder)]
        for track in tracks { try await track.stream.startCapture() }
        try Data("ready".utf8).write(to: folder.appendingPathComponent("ready"))
        let file = folder.appendingPathComponent("start")
        for _ in 0..<400 {
            if FileManager.default.fileExists(atPath: file.path) { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let text = try String(contentsOf: file, encoding: .utf8)
        guard let time = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw CaptureFailure.start
        }
        let start = CACurrentMediaTime() + time - Date().timeIntervalSince1970
        for track in tracks { track.queue.sync { track.epoch = start } }
        let wait = start + 30.25 - CACurrentMediaTime()
        guard wait > 0 && wait < 60 else { throw CaptureFailure.start }
        try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        for track in tracks { try await track.finish() }
    }
}
