#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

extension Host {
    func png() -> Data {
        #if os(macOS)
            let rect = frame.bounds
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(rect.width * 2), pixelsHigh: Int(rect.height * 2),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            rep.size = rect.size
            frame.layoutSubtreeIfNeeded()
            frame.cacheDisplay(in: rect, to: rep)
            return rep.representation(using: .png, properties: [:])!
        #else
            frame.layoutIfNeeded()
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            return UIGraphicsImageRenderer(bounds: frame.bounds, format: format).pngData { ctx in
                frame.layer.render(in: ctx.cgContext)
            }
        #endif
    }

    func audit(_ parent: APSKPlatformView, _ result: inout [String], scrollable: Bool = false) -> Int {
        var count = 0
        for view in parent.subviews where !view.isHidden {
            #if os(iOS)
                // UIKit parks its transient scroll indicators outside the window.
                // Walk the mounted document, not scroll-view decorations.
                if parent is UIScrollView && view.componentID != "ScrollContent" { continue }
            #endif
            let scrolling = scrollable || parent is NativeScroll
            let key = view.componentID.isEmpty ? String(describing: type(of: view)) : view.componentID
            let local = parent.bounds.insetBy(dx: -0.51, dy: -0.51)
            #if os(macOS)
                let document = parent is NSClipView
            #else
                let document = parent is UIScrollView
            #endif
            if !document && !local.contains(view.frame) {
                result.append("\(key) \(view.frame) outside \(parent.componentID) \(parent.bounds)")
            }
            let converted = view.convert(view.bounds, to: frame)
            let window = frame.bounds.insetBy(dx: -0.51, dy: -0.51)
            if converted.minX < window.minX || converted.maxX > window.maxX
                || (!scrolling && !window.contains(converted))
            {
                result.append("\(key) outside window \(converted)")
            }
            if (view is NativeLabel || view is NativeButton || view is BrandImage || view is BrandEditor
                || view is BrandSlider) && (view.bounds.width < 1 || view.bounds.height < 1)
            {
                result.append("\(key) has no visible area \(view.frame)")
            }
            count += 1
            #if os(macOS)
                if view is NSControl || view is NSTextView { continue }
            #else
                if view is UIControl || view is UITextView { continue }
            #endif
            count += audit(view, &result, scrollable: scrolling)
        }
        return count
    }

    func captures() throws {
        guard let target else { return }
        let chapters = [
            "03-list", "06-full-form", "01-empty", "02-add-pet", "04-detail-edit", "05a-remove-confirm",
            "05b-remove-after", "07a-signin", "07b-loading",
        ]
        #if os(macOS)
            let platform = "mac"
            let sizes = [(1280, 820, 44, 0), (900, 640, 44, 0), (1440, 900, 44, 0)]
        #else
            let platform = "iphone"
            let sizes = [(393, 852, 59, 34), (375, 667, 20, 0), (402, 874, 62, 34), (440, 956, 62, 34)]
        #endif
        var report = "platform,size,large,dark,screen,nodes,violations\n"
        var failures = [String]()
        for (w, h, t, b) in sizes {
            content?.isHidden = true
            content = nil
            top = CGFloat(t)
            bottom = CGFloat(b)
            frame.frame = CGRect(x: 0, y: 0, width: w, height: h)
            for large in [false, true] {
                for dark in [false, true] {
                    flags = (flags & 1) | (large ? 2 : 0) | (dark ? 4 : 0)
                    for name in chapters {
                        let chapter = name.split(separator: "-")[0]
                        guard render("start" + chapter) else {
                            write("failure.txt", "Could not render \(name)")
                            return
                        }
                        let key = name + "-" + platform + (dark ? "-dark" : "")
                        if environment["PET_AUDIT_IMAGES"] != nil && !dark {
                            try png().write(to: target.appendingPathComponent(key + "-\(w)-\(large).png"))
                        }
                        if w == sizes[0].0 && !large {
                            try png().write(to: target.appendingPathComponent(key + ".png"))
                        }
                        var issues = [String]()
                        let count = audit(frame, &issues)
                        let row = "\(platform),\(w)x\(h),\(large),\(dark),\(name),\(count),\(issues.count)"
                        report += row + "\n"
                        failures += issues.map { row + " " + $0 }
                    }
                }
            }
        }
        write(platform + "-issues.txt", failures.joined(separator: "\n"))
        write(platform + ".csv", report)
        if failures.isEmpty {
            write("finished", "done")
        } else {
            write("failure.txt", "\(failures.count) geometry violations")
        }
    }
}
