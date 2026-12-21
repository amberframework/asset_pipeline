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
    let external = ProcessInfo.processInfo.environment["PET_WINDOW_CAPTURE"] != nil
    let folder: URL
    private var movie: Movie?
    let width: Int, height: Int
    var encoded = 0
    var link: CADisplayLink?
    var ticks = [Double]()
    var stamps = [Double]()
    private var observer: CFRunLoopObserver?
    private var passStart: Double?
    private var passes = [(Double, Double)]()
    var log = ""
    var start: Double = .infinity
    var timer: Timer?
    var next = 0
    private var guide: TouchGuide?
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

    @MainActor private final class Movie {
        let writer: AVAssetWriter
        let input: AVAssetWriterInput
        let output: AVAssetWriterInputPixelBufferAdaptor
        let raw: FileHandle
        let rawPath: URL

        init(_ folder: URL, _ platform: String, _ width: Int, _ height: Int) throws {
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
            writer.add(input)
            rawPath = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            guard FileManager.default.createFile(atPath: rawPath.path, contents: nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            do {
                raw = try FileHandle(forUpdating: rawPath)
            } catch {
                try? FileManager.default.removeItem(at: rawPath)
                throw error
            }
        }
    }

    init(_ host: Host, folder: URL) {
        self.host = host
        self.folder = folder
        width = Int(host.frame.bounds.width) / 2 * 2
        height = Int(host.frame.bounds.height) / 2 * 2
        // Profiling and external recording need only the clocks. They must
        // work without an encoder, a pixel pool or a writable system temp.
        super.init()
        if !profile && !external {
            do {
                let movie = try Movie(folder, platform, width, height)
                self.movie = movie
                guard movie.writer.startWriting() else {
                    failAndExit(movie.writer.error?.localizedDescription ?? "Could not start recording")
                    return
                }
                movie.writer.startSession(atSourceTime: .zero)
            } catch {
                failAndExit(error.localizedDescription)
                return
            }
        }
        #if os(macOS)
            link = host.frame.window?.displayLink(target: self, selector: #selector(tick(_:)))
                ?? (NSScreen.main ?? NSScreen.screens.first)?.displayLink(target: self, selector: #selector(tick(_:)))
        #else
            link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        #endif
        link?.add(to: .main, forMode: .common)
        // Keep main-thread work separate from the display-link timestamps.
        // Include layout and the Core Animation commit before sleeping.
        let phases = CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue
        observer = CFRunLoopObserverCreateWithHandler(nil, phases, true, CFIndex.max) { [weak self] _, phase in
            MainActor.assumeIsolated {
                guard let self, self.start.isFinite else { return }
                let now = CACurrentMediaTime() - self.start
                if phase == .afterWaiting {
                    self.passStart = now
                } else if let begin = self.passStart, now > 0, now > begin {
                    self.passes.append((begin, now))
                    self.passStart = nil
                }
            }
        }
        if let observer { CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes) }
        timer = Timer.scheduledTimer(
            timeInterval: 1 / 120, target: self, selector: #selector(pulse), userInfo: nil, repeats: true)
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .latencyCritical], reason: "Record the live demo")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard self.recording else { return }
            if !self.profile {
                self.guide = TouchGuide(host)
                if !self.external { self.append(-1) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                guard self.recording else { return }
                self.save("ready", self.platform)
            }
        }
    }
    func save(_ name: String, _ text: String) {
        try? Data(text.utf8).write(to: folder.appendingPathComponent(name))
    }
    @objc func tick(_ sender: CADisplayLink) {
        let time = sender.timestamp - start
        if time >= 0 && time < 30 { ticks.append(time) }
        if start.isFinite && (profile || external) { advance() }
    }
    @objc func pulse() {
        guard recording else { return }
        if !start.isFinite {
            guard
                let epoch = try? String(contentsOf: folder.appendingPathComponent("start"), encoding: .utf8),
                let absolute = Double(epoch.trimmingCharacters(in: .whitespacesAndNewlines))
            else { return }
            start = CACurrentMediaTime() + absolute - Date().timeIntervalSince1970
            if link != nil && (profile || external) { timer?.invalidate() }
            return
        }
        if link == nil || (!profile && !external) { advance() }
    }

    private func advance() {
        guard recording else { return }
        let elapsed = CACurrentMediaTime() - start
        if elapsed < 0 { return }
        if elapsed >= 30 {
            finish()
            return
        }
        guide?.prepare(next, time: elapsed)
        let previous = next
        while next < Self.events.count && elapsed >= Self.events[next].0 {
            let (planned, event, value) = Self.events[next]
            log += "\(planned),\(CACurrentMediaTime()-start),\(event),\(host.page)\n"
            switch event {
            case "ready", "loading", "land": break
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
        guide?.draw(elapsed, event: previous == next ? nil : previous)
        guard !external else { return }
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
        let reserve = min(0.70, max(0.018, readCost * 1.6))
        guard deadline - elapsed > reserve || (next == Self.events.count && (stamps.last ?? 0) < 29)
        else { return }
        autoreleasepool { append(elapsed) }
        let finished = CACurrentMediaTime() - start
        readCost = max(finished - elapsed, readCost * 0.8)
        let moving = elapsed <= motionUntil || deadline - elapsed <= 0.55 || elapsed - Self.events[max(0, next - 1)].0 <= 0.48
        nextRead = max(finished + 1 / 120, moving ? elapsed + 1 / 36 : min(deadline - 0.5, elapsed + 0.35))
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
        guard elapsed >= 0, let bytes = ctx.data, let raw = movie?.raw else { return }
        do {
            try raw.write(contentsOf: Data(bytesNoCopy: bytes, count: width * height * 4, deallocator: .none))
            stamps.append(elapsed)
        } catch {
            failAndExit(error.localizedDescription)
        }
    }

    private func stopCapture() {
        recording = false
        link?.invalidate()
        timer?.invalidate()
        if let observer { CFRunLoopObserverInvalidate(observer) }
    }

    private func failAndExit(_ message: String) {
        stopCapture()
        if let movie, movie.writer.status == .writing { movie.writer.cancelWriting() }
        closeAndExit(message)
    }

    private func closeAndExit(_ status: String) {
        if let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
        if let movie {
            try? movie.raw.close()
            try? FileManager.default.removeItem(at: movie.rawPath)
            self.movie = nil
        }
        save("done", status)
        #if os(macOS)
            NSApp.terminate(nil)
        #endif
    }

    func finish() {
        stopCapture()
        save(platform + "-passes.csv", passes.map { "\($0.0),\($0.1)" }.joined(separator: "\n"))
        if let guide {
            save(platform + "-touches.csv", guide.log)
            guard !guide.log.contains(",missing"), !guide.log.contains(",outside") else {
                failAndExit("unavailable touch point")
                return
            }
        }
        save(platform + "-actions.csv", log)
        save(platform + "-display.csv", ticks.map { String($0) }.joined(separator: "\n"))
        save(platform + "-samples.csv", stamps.map { String($0) }.joined(separator: "\n"))
        guard let movie else {
            if ticks.isEmpty { failAndExit("No display clock available for profiling") }
            else { closeAndExit("ok") }
            return
        }
        guard !stamps.isEmpty else {
            failAndExit("no captured frames")
            return
        }
        do { try movie.raw.seek(toOffset: 0) } catch {
            failAndExit(error.localizedDescription)
            return
        }
        // AVFoundation may apply back pressure for many seconds on a VM.
        // Feed it only when it requests data, after the live timeline ends.
        movie.input.requestMediaDataWhenReady(on: .main) {
            MainActor.assumeIsolated { self.drain(movie) }
        }
    }
    private func drain(_ movie: Movie) {
        guard movie === self.movie else { return }
        let input = movie.input, output = movie.output, writer = movie.writer
        guard let pool = output.pixelBufferPool else {
            failAndExit("No pixel pool")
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
                guard let bytes = try? movie.raw.read(upToCount: stride * height), bytes.count == stride * height
                else { return false }
                guard CVPixelBufferLockBaseAddress(pixel, []) == kCVReturnSuccess else { return false }
                let copied = bytes.withUnsafeBytes { source -> Bool in
                    guard let destination = CVPixelBufferGetBaseAddress(pixel), let base = source.baseAddress else { return false }
                    let row = CVPixelBufferGetBytesPerRow(pixel)
                    for y in 0..<height { memcpy(destination + y * row, base + y * stride, stride) }
                    return true
                }
                CVPixelBufferUnlockBaseAddress(pixel, [])
                guard copied else { return false }
                let time = CMTime(seconds: index == 0 ? 0 : stamps[index], preferredTimescale: 60000)
                return output.append(pixel, withPresentationTime: time)
            }
            if !ok {
                failAndExit("Could not encode a captured frame")
                return
            }
            encoded += 1
        }
        guard encoded == stamps.count else { return }
        encoded += 1
        writer.endSession(atSourceTime: CMTime(seconds: 30, preferredTimescale: 60000))

        input.markAsFinished()
        writer.finishWriting {
            DispatchQueue.main.async {
                guard self.movie === movie else { return }
                guard movie.writer.status == .completed else {
                    self.failAndExit(movie.writer.error?.localizedDescription ?? "Movie writer did not complete")
                    return
                }
                self.closeAndExit("ok")
            }
        }
    }
}
