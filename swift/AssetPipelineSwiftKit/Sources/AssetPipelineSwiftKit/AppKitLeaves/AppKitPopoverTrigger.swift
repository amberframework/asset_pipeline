// AppKitPopoverTrigger — a `UI::Popover` with a `trigger_label` as an AppKit
// button that shows an `NSPopover` relative to itself (wave C6a). The
// preferred edge comes from the popover's `arrow_edge`; AppKit moves the
// popover to another edge when the preferred one would leave the screen,
// so it stays fully on screen (Seth's catalog note).

#if os(macOS)
import AppKit
import Foundation

final class APSKAppKitPopoverTrigger: NSButton, NSPopoverDelegate {
    let popover = NSPopover()
    let preferredEdge: NSRectEdge
    let dismissToken: UInt64

    init(label: String, content: NSView?, preferredEdge: NSRectEdge, size: NSSize?, dismissToken: UInt64) {
        self.preferredEdge = preferredEdge
        self.dismissToken = dismissToken
        super.init(frame: .zero)
        bezelStyle = .push
        title = label
        translatesAutoresizingMaskIntoConstraints = false
        target = self
        action = #selector(toggle)
        let controller = NSViewController()
        let host = NSView()
        if let content {
            content.translatesAutoresizingMaskIntoConstraints = false
            host.addSubview(content)
            NSLayoutConstraint.activate([
                content.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 14),
                content.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -14),
                content.topAnchor.constraint(equalTo: host.topAnchor, constant: 14),
                content.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -14),
            ])
        }
        controller.view = host
        if let size { popover.contentSize = size } else {
            let fitting = host.fittingSize
            popover.contentSize = NSSize(width: max(fitting.width, 200), height: max(fitting.height, 60))
        }
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc func toggle() {
        if popover.isShown { popover.performClose(self) } else { show() }
    }

    func show() {
        // Reduce Motion is read each time, so a change while the app runs applies.
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.show(relativeTo: bounds, of: self,
                     preferredEdge: apskPopoverEdge(preferredEdge,
                                                    rightToLeft: userInterfaceLayoutDirection == .rightToLeft))
    }

    func popoverDidClose(_ notification: Notification) {
        CallbackBridge.fire(token: dismissToken, value: 0)
    }

    /// The popover window's frame in screen coordinates, or `.zero` when it
    /// is not shown.
    var popoverScreenFrame: NSRect {
        popover.contentViewController?.view.window?.frame ?? .zero
    }
}

/// Maps `UI::Popover#arrow_edge` to the edge of the trigger the popover
/// attaches to, through `APSKPopoverSide` (shared with iOS and the web).
/// The edge is in the trigger's own geometry, and an `NSButton` is
/// flipped, so `.maxY` is its bottom edge. Leading and trailing are the
/// left-to-right sides (`.minX` leading, `.maxX` trailing), as the iOS
/// `.left` / `.right` arrows are.
func apskPopoverEdge(_ raw: Int32) -> NSRectEdge {
    switch APSKPopoverSide.opening(forArrowEdge: raw) {
    case .below: return .maxY
    case .above: return .minY
    case .trailing: return .maxX
    case .leading: return .minX
    }
}

/// The edge for the trigger's layout direction: leading and trailing are
/// logical (as on the web), so `.minX` and `.maxX` swap in right-to-left.
func apskPopoverEdge(_ edge: NSRectEdge, rightToLeft: Bool) -> NSRectEdge {
    guard rightToLeft else { return edge }
    switch edge {
    case .minX: return .maxX
    case .maxX: return .minX
    default: return edge
    }
}

/// Builds the trigger. `content` (+0, may be NULL) is the detached
/// rendered content. `width`/`height` of 0 or less size the popover to its
/// content. Returns a +1 retained view.
@_cdecl("apsk_make_popover_trigger")
public func apskMakePopoverTrigger(
    _ cLabel: UnsafePointer<CChar>?,
    _ contentPointer: UnsafeMutableRawPointer?,
    _ arrowEdge: Int32,
    _ width: Double,
    _ height: Double,
    _ dismissToken: UInt64
) -> UnsafeMutableRawPointer {
    let content = contentPointer.map { Unmanaged<NSView>.fromOpaque($0).takeUnretainedValue() }
    let size = width > 0 && height > 0 ? NSSize(width: width, height: height) : nil
    let trigger = APSKAppKitPopoverTrigger(label: cLabel.map { String(cString: $0) } ?? "", content: content,
                                           preferredEdge: apskPopoverEdge(arrowEdge), size: size,
                                           dismissToken: dismissToken)
    return Unmanaged.passRetained(trigger).toOpaque()
}

/// Shows the popover (native specs, captures).
@_cdecl("apsk_popover_trigger_show")
public func apskPopoverTriggerShow(_ viewPointer: UnsafeMutableRawPointer) {
    (Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue() as? APSKAppKitPopoverTrigger)?.show()
}

/// Writes the popover window's screen frame and the visible frame of the
/// screen it is on (x, y, width, height each). Returns 1 when shown.
@_cdecl("apsk_popover_trigger_frames")
public func apskPopoverTriggerFrames(_ viewPointer: UnsafeMutableRawPointer, _ out: UnsafeMutablePointer<Double>) -> Int32 {
    guard let trigger = Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue() as? APSKAppKitPopoverTrigger,
          trigger.popover.isShown else { return 0 }
    let frame = trigger.popoverScreenFrame
    let visible = (trigger.popover.contentViewController?.view.window?.screen ?? NSScreen.main)?.visibleFrame ?? .zero
    for (index, value) in [frame.minX, frame.minY, frame.width, frame.height,
                           visible.minX, visible.minY, visible.width, visible.height].enumerated() {
        out[index] = Double(value)
    }
    return 1
}

/// Closes the popover at once.
@_cdecl("apsk_popover_trigger_close")
public func apskPopoverTriggerClose(_ viewPointer: UnsafeMutableRawPointer) {
    (Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue() as? APSKAppKitPopoverTrigger)?.popover.close()
}
#endif
