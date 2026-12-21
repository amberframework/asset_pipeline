#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

// This spec runs against the app's window, native font resources and installed
// gesture recognizers. Read the glyphs, not the field's constraint rectangle.
@MainActor final class FocusSpec {
    let host: Host
    let folder: URL
    var report = ""
    var passed = true
    init(_ host: Host) {
        self.host = host
        #if os(macOS)
            folder = URL(fileURLWithPath: host.environment["PET_FOCUS"]!)
        #else
            folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("focus")
        #endif
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func check(_ condition: Bool, _ name: String) {
        passed = passed && condition
        report += (condition ? "PASS " : "FAIL ") + name + "\n"
    }

    func capture(_ field: BrandEditor, _ stage: String) -> [Int] {
        let rect = field.bounds
        #if os(macOS)
            let scale = field.window!.backingScaleFactor
            if let input = field.editor as? NSTextField, let editor = input.currentEditor() as? NSTextView {
                report += "field \(input.frame) font \(input.font?.fontName ?? "missing"), editor \(editor.frame) font \(editor.font?.fontName ?? "missing"), origin \(editor.textContainerOrigin)\n"
            }
            field.window!.displayIfNeeded()
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(rect.width * scale),
                pixelsHigh: Int(rect.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = rect.size
            field.cacheDisplay(in: rect, to: rep)
            let image = rep.cgImage!
            let png = rep.representation(using: .png, properties: [:])!
        #else
            let scale = field.window!.screen.scale
            host.frame.layoutIfNeeded()
            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            let rendered = UIGraphicsImageRenderer(bounds: rect, format: format).image { context in
                field.layer.render(in: context.cgContext)
            }
            let image = rendered.cgImage!
            let png = rendered.pngData()!
        #endif
        try! png.write(to: folder.appendingPathComponent(stage + ".png"))
        let w = image.width, h = image.height
        let pixels = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        pixels.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let data = pixels.data!.assumingMemoryBound(to: UInt8.self)
        // Sample the beginning of a long email, well inside the border and before the caret.
        let rows = (Int(4 * scale)..<(h - Int(4 * scale))).filter { y in
            var ink = 0
            for x in Int(14 * scale)..<min(w, Int(112 * scale)) {
                let i = (y * w + x) * 4
                if data[i + 3] > 220 && data[i + 1] < 145 { ink += 1 }
            }
            return ink >= 2
        }
        report += "\(stage) \(w)x\(h) @\(scale) ink rows \(rows)\n"
        return rows
    }

    func run() {
        let email = host.content.findComponent("email") as! BrandEditor
        let password = host.content.findComponent("password") as! BrandEditor
        let window = host.frame.window!
        #if os(macOS)
            window.makeFirstResponder(nil)
        #else
            window.endEditing(true)
        #endif
        let resting = capture(email, "resting")
        #if os(macOS)
            @MainActor func focus(_ field: BrandEditor) {
                window.makeFirstResponder(field.editor)
                if let editor = (field.editor as? NSTextField)?.currentEditor() {
                    editor.selectedRange = NSRange(location: editor.string.utf16.count, length: 0)
                }
            }
            @MainActor func active(_ field: BrandEditor) -> Bool {
                guard let editor = (field.editor as? NSTextField)?.currentEditor() else { return false }
                return window.firstResponder === editor
            }
        #else
            @MainActor func focus(_ field: BrandEditor) { field.editor.becomeFirstResponder() }
            @MainActor func active(_ field: BrandEditor) -> Bool { field.editor.isFirstResponder }
        #endif
        check(!active(email), "resting field")
        focus(email)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in
            check(active(email), "email is the live first responder")
            let focused = capture(email, "focused")
            check(resting.count >= 8 && focused == resting, "focused and resting glyph rows coincide")
            #if os(macOS)
                let surface = window.contentView!
                let installed = surface.gestureRecognizers
            #else
                let surface = window
                let installed = surface.gestureRecognizers ?? []
            #endif
            let gestures = installed.compactMap { $0 as? BackgroundClick }
            check(gestures.count == 1, "one library gesture per window")
            let gesture = gestures.first
            @MainActor func click(_ view: APSKPlatformView) {
                let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
                gesture?.dismiss(at: view.convert(center, to: surface))
            }
            click(email.editor)
            check(active(email), "editing survives an inside hit")
            click(host.content.findComponent("signin")!)
            check(active(email), "button hit goes to the control")
            focus(password)
            check(active(password) && !active(email), "second field receives focus")
            gesture?.dismiss(at: CGPoint(x: 4, y: 4))
            check(!active(password) && !active(email), "outside hit resigns first responder")
            check(!password.border.focusActive, "focus ring cleared")
            check(capture(email, "resigned") == resting, "resting pixels restored")
            try! Data(report.utf8).write(to: folder.appendingPathComponent("focus.txt"))
            try! Data((passed ? "ok" : "failed").utf8).write(to: folder.appendingPathComponent("done"))
            #if os(macOS)
                NSApp.terminate(nil)
            #endif
        }
    }
}
