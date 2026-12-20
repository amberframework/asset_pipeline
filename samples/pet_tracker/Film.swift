import AVFoundation

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

// The native hosts use one wall-clock cue, then a monotonic clock. No stored
// screen images, timeline seek, or offscreen reconstruction of the action.
@MainActor final class Film: NSObject {
    let host: Host
    let profile = ProcessInfo.processInfo.environment["PET_PROFILE"] != nil
    let folder: URL
    let writer: AVAssetWriter
    let input: AVAssetWriterInput
    let output: AVAssetWriterInputPixelBufferAdaptor
    let width: Int, height: Int
    let raw: FileHandle
    let rawPath: URL
    var encoded = 0
    var link: CADisplayLink?
    var ticks = [Double]()
    var stamps = [Double]()
    var log = ""
    var start: Double = .infinity
    var timer: Timer?
    var next = 0
    var motionUntil: Double = 0
    var nextRead: Double = 0
    var readCost: Double = 0
    var recording = true
    private var activity: NSObjectProtocol?
    #if os(macOS)
        let platform = "mac"
    #else
        let platform = "iphone"
    #endif

    // Intermediate steps travel through exactly the same actions as edits
    // from the fields, the segmented control, the slider and the stepper.
    static let events: [(Double, String, String)] = [
        (0, "ready", ""), (0.95, "signin", ""), (3.2, "loading", ""),
        (6.2, "open", "1"), (9.6, "back", ""), (12, "add", ""),
        (12.9, "name", "P"), (13.08, "name", "Pi"), (13.26, "name", "Pip"),
        (13.9, "species", "Rabbit"), (14.55, "age", "3"), (15.1, "age", "1"),
        (15.73, "group", "2"), (16.4, "person", ""), (16.8, "person", ""),
        (17.1, "notes", "Curious Dutch rabbit arriving with a bonded littermate."),
        (
            17.65, "notes",
            "Curious Dutch rabbit arriving with a bonded littermate. Loves timothy hay and calm pens."
        ),
        (18.8, "save", ""), (21, "land", ""), (24, "toggle", "3"), (26.4, "filter", "2"), (28.2, "theme", ""),
    ]

    init(_ host: Host, folder: URL) throws {
        self.host = host
        self.folder = folder
        rawPath = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        guard FileManager.default.createFile(atPath: rawPath.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        raw = try FileHandle(forUpdating: rawPath)
        width = Int(host.frame.bounds.width) / 2 * 2
        height = Int(host.frame.bounds.height) / 2 * 2
        writer = try AVAssetWriter(url: folder.appendingPathComponent(platform + ".mp4"), fileType: .mp4)
        input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: 5_000_000, AVVideoAllowFrameReorderingKey: false,
                ],
            ])
        input.expectsMediaDataInRealTime = false
        output = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            ])
        super.init()
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        #if os(macOS)
            link = NSScreen.main?.displayLink(target: self, selector: #selector(tick(_:)))
        #else
            link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        #endif
        link?.add(to: .main, forMode: .common)
        timer = Timer.scheduledTimer(
            timeInterval: 1 / 120, target: self, selector: #selector(pulse), userInfo: nil, repeats: true)
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .latencyCritical], reason: "Record the live demo")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if !self.profile { self.append(-1) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.save("ready", self.platform) }
        }
    }
    func save(_ name: String, _ text: String) {
        try? Data(text.utf8).write(to: folder.appendingPathComponent(name))
    }
    @objc func tick(_ sender: CADisplayLink) {
        let time = sender.timestamp - start
        if time >= 0 && time < 30 { ticks.append(time) }
    }
    @objc func pulse() {
        guard recording else { return }
        if !start.isFinite {
            guard
                let epoch = try? String(contentsOf: folder.appendingPathComponent("start"), encoding: .utf8),
                let absolute = Double(epoch.trimmingCharacters(in: .whitespacesAndNewlines))
            else { return }
            start = CACurrentMediaTime() + absolute - Date().timeIntervalSince1970
            return
        }
        let elapsed = CACurrentMediaTime() - start
        if elapsed < 0 { return }
        if elapsed >= 30 {
            finish()
            return
        }
        let previous = next
        while next < Self.events.count && elapsed >= Self.events[next].0 {
            let (planned, event, value) = Self.events[next]
            log += "\(planned),\(CACurrentMediaTime()-start),\(event),\(host.page)\n"
            switch event {
            case "ready", "loading", "land": break
            case "theme":
                host.flags |= 4
                host.render("theme")
            case "name", "notes":
                if let field = host.content.findComponent(event) as? BrandEditor {
                    #if os(macOS)
                        (field.editor as? NSTextField)?.stringValue = value
                        (field.editor as? NSTextView)?.string = value
                    #else
                        (field.editor as? UITextField)?.text = value
                        (field.editor as? UITextView)?.text = value
                    #endif
                    field.updated(value)
                }
            default: host.send(event, value)
            }
            let hold: Double
            switch event {
            case "signin": hold = 4.1
            case "save": hold = 2.25
            case "ready", "land", "loading": hold = 0.1
            case "open", "back", "add", "theme": hold = 0.7
            default: hold = 0.25
            }
            motionUntil = max(motionUntil, elapsed + hold)
            next += 1
        }
        guard !profile else { return }
        // Let AppKit/UIKit commit the edit before asking for the presentation
        // layer. A synchronous read in the event handler records the old frame
        // and can delay the start of the actual animation on a software GPU.
        if next != previous && next > 1 {
            nextRead = CACurrentMediaTime() - start + 1 / 60
            return
        }
        guard elapsed >= nextRead else { return }
        let deadline = next < Self.events.count ? Self.events[next].0 : 30
        // Reserve measured readback time ahead of the next input. Keep real
        // timestamps, including gaps when the VM cannot service the display.
        let reserve = min(0.70, max(0.10, readCost * 1.6))
        guard deadline - elapsed > reserve || (next == Self.events.count && (stamps.last ?? 0) < 29)
        else { return }
        autoreleasepool { append(elapsed) }
        let finished = CACurrentMediaTime() - start
        readCost = max(finished - elapsed, readCost * 0.8)
        nextRead = max(finished + 1 / 60, elapsed + (elapsed <= motionUntil ? 1 / 30 : 0.65))
    }
    func append(_ elapsed: Double) {
        guard
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue
                    | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { return }
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(
            x: CGFloat(width) / host.frame.bounds.width, y: -CGFloat(height) / host.frame.bounds.height)
        ctx.setFillColor(ComponentStyle.color("canvas").cgColor)
        ctx.fill(host.frame.bounds)
        #if os(macOS)
            guard let layer = host.frame.layer else { return }
        #else
            let layer = host.frame.layer
        #endif
        (layer.presentation() ?? layer).render(in: ctx)
        guard elapsed >= 0, let bytes = ctx.data else { return }
        do {
            try raw.write(contentsOf: Data(bytesNoCopy: bytes, count: width * height * 4, deallocator: .none))
            stamps.append(elapsed)
        } catch {
            save("done", error.localizedDescription)
            recording = false
        }
    }
    func finish() {
        recording = false
        link?.invalidate()
        timer?.invalidate()
        save(platform + "-actions.csv", log)
        save(platform + "-display.csv", ticks.map { String($0) }.joined(separator: "\n"))
        save(platform + "-samples.csv", stamps.map { String($0) }.joined(separator: "\n"))
        if profile {
            writer.cancelWriting()
            try? raw.close()
            try? FileManager.default.removeItem(at: rawPath)
            save("done", "ok")
            #if os(macOS)
                NSApp.terminate(nil)
            #endif
            return
        }
        do { try raw.seek(toOffset: 0) } catch {
            save("done", error.localizedDescription)
            return
        }
        // AVFoundation may apply back pressure for many seconds on a VM.
        // Feed it only when it requests data, after the live timeline ends.
        input.requestMediaDataWhenReady(on: .main) {
            MainActor.assumeIsolated { self.drain() }
        }
    }
    private func drain() {
        guard let pool = output.pixelBufferPool else {
            save("done", "No pixel pool")
            return
        }
        while encoded < stamps.count && input.isReadyForMoreMediaData {
            let index = encoded
            let ok = autoreleasepool {
                var buffer: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                    let pixel = buffer
                else { return false }
                let stride = width * 4
                guard let bytes = try? raw.read(upToCount: stride * height), bytes.count == stride * height
                else { return false }
                CVPixelBufferLockBaseAddress(pixel, [])
                let destination = CVPixelBufferGetBaseAddress(pixel)!
                let row = CVPixelBufferGetBytesPerRow(pixel)
                bytes.withUnsafeBytes { source in
                    for y in 0..<height {
                        memcpy(destination + y * row, source.baseAddress! + y * stride, stride)
                    }
                }
                CVPixelBufferUnlockBaseAddress(pixel, [])
                let time = CMTime(seconds: index == 0 ? 0 : stamps[index], preferredTimescale: 60000)
                return output.append(pixel, withPresentationTime: time)
            }
            if !ok {
                input.markAsFinished()
                save("done", "Could not encode a captured frame")
                return
            }
            encoded += 1
        }
        guard encoded == stamps.count else { return }
        encoded += 1
        try? raw.close()
        try? FileManager.default.removeItem(at: rawPath)
        writer.endSession(atSourceTime: CMTime(seconds: 30, preferredTimescale: 60000))

        input.markAsFinished()
        writer.finishWriting {
            DispatchQueue.main.async {
                if let activity = self.activity { ProcessInfo.processInfo.endActivity(activity) }
                self.save("done", self.writer.error?.localizedDescription ?? "ok")
                #if os(macOS)
                    NSApp.terminate(nil)
                #endif
            }
        }
    }
}
