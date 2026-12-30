#if os(macOS)
import AppKit
typealias AuditView = NSView
#else
import UIKit
typealias AuditView = UIView
#endif

// Use converted bounds, including transforms and nonzero scroll origins.
// Hosted SwiftUI elements are represented by their native hosting views.
@MainActor
struct NativeLayout {
    let root: AuditView
    private(set) var count = 0
    private(set) var measurements: [String] = []
    private(set) var failures: [String] = []

    mutating func walk(_ view: AuditView, path: String = "", scrolling: Bool = false) {
        guard !view.isHidden else { return }
        let name = String(describing: type(of: view)).prefix(64)
        #if os(macOS)
        let identifier = view.identifier?.rawValue
        let content = view is NSControl || view is NSTextView
        let scroll = view as? NSClipView
        let height = scroll?.documentView?.bounds.height
        #else
        let identifier = view.accessibilityIdentifier
        let content = view is UIControl || view is UITextView || view is UILabel
        let scroll = view as? UIScrollView
        let height = scroll?.contentSize.height
        #endif
        var tag = identifier ?? String(name)
        #if os(iOS)
        if let stack = view.superview as? UIStackView, let index = stack.arrangedSubviews.firstIndex(of: view) {
            tag += "[\(index)]"
        }
        if identifier == "cascade-root-fallback" { failures.append("missing native screen") }
        #endif
        let here = path + "/" + tag
        let checked = view !== root && (content || identifier != nil ||
            name.contains("Hosting") || name.contains("Card") || scroll != nil)
        if checked, let parent = view.superview {
            count += 1
            let rect = view.convert(view.bounds, to: parent)
            var box = parent.bounds
            #if os(macOS)
            if let clip = parent as? NSClipView {
                box = Bounds.vertical(box, height: clip.documentView?.bounds.height ?? 0)
            }
            #else
            if let clip = parent as? UIScrollView {
                box = Bounds.vertical(box, height: clip.contentSize.height)
            }
            #endif
            if !Bounds.contains(box, rect) {
                failures.append("\(here) parent \(rect) outside \(box)")
            }
            let frame = view.convert(view.bounds, to: root)
            measurements.append("frame \(here) \(frame)")
            #if os(iOS)
            // A host can be compressed by a conflicting stack constraint
            // even while the SwiftUI button inside draws at its required width.
            for rule in view.constraints where rule.firstItem === view &&
                rule.firstAttribute == .width && rule.secondItem == nil &&
                rule.isActive && rule.relation != .lessThanOrEqual &&
                (rule.priority == .required || (name.contains("Hosting") &&
                 rule.relation == .greaterThanOrEqual && rule.priority.rawValue == 500)) &&
                rule.constant > view.bounds.width + 0.0000001 {
                // objc_constrain_minimum_width installs its minimum at
                // priority 500. Measure the content, too. A preference
                // alone is not evidence that the control draws outside.
                let proposed = view.sizeThatFits(view.bounds.size).width
                let width = rule.priority == .required ? rule.constant : proposed
                if width > view.bounds.width + 0.0000001 {
                    let drawn = frame.insetBy(dx: (frame.width - width) / 2, dy: 0)
                    failures.append("\(here) content \(drawn) outside host \(frame), window \(root.bounds)")
                }
                measurements.append("minimum \(here) \(rule.constant) fitted \(proposed)")
            }
            #endif
            var safe = root.bounds
            if scrolling {
                safe.origin.y = frame.minY
                safe.size.height = frame.height
            }
            if !Bounds.contains(safe, frame) {
                failures.append("\(here) window \(frame) outside \(safe)")
            }
        }
        for child in view.subviews {
            walk(child, path: here, scrolling: scrolling || (height ?? 0) > view.bounds.height)
        }
    }

    mutating func report(_ title: String) -> String {
        walk(root)
        if count == 0 { failures.append("missing native content") }
        let status = failures.isEmpty ? "PASS" : "FAIL"
        return (["\(status) \(title) views=\(count) faults=\(failures.count)"] +
                (failures + (title.hasPrefix("320x") ? measurements : [])).map { "  " + $0 }).joined(separator: "\n") + "\n"
    }
}
