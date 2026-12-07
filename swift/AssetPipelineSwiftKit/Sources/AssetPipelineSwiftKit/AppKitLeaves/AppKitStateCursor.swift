// AppKitStateCursor — the native half of `UI::Effects::StateCursor` (wave
// C6a, survey row 15). The effect reaches the host `NSView` through the
// layer's delegate and makes one cursor-update `NSTrackingArea` there at
// attach. While the pointer is over the view AppKit asks for the cursor,
// and the effect answers with the named cursor, or `operationNotAllowed`
// while `apply(state:)` reports disabled.
//
// It lives outside `Effects/`, which stays Foundation and QuartzCore only.

#if os(macOS)
import AppKit
import Foundation
import QuartzCore

/// The cursor names, in the order of the Crystal enum
/// (`UI::Effects::StateCursor::Cursor`).
public enum APSKStateCursorName: Int32 {
    case arrow = 0
    case pointingHand = 1
    case iBeam = 2
    case openHand = 3
    case crosshair = 4

    var cursor: NSCursor {
        switch self {
        case .arrow: return .arrow
        case .pointingHand: return .pointingHand
        case .iBeam: return .iBeam
        case .openHand: return .openHand
        case .crosshair: return .crosshair
        }
    }
}

/// Answers the tracking area's cursor updates for one view.
final class APSKStateCursorResponder: NSResponder {
    weak var effect: APSKStateCursorEffect?

    override func cursorUpdate(with event: NSEvent) {
        effect?.currentCursor.set()
    }
}

public final class APSKStateCursorEffect: APSKEffect {
    public let name: APSKStateCursorName
    public private(set) var isDisabled = false
    private weak var hostView: NSView?
    private var trackingArea: NSTrackingArea?
    private let responder = APSKStateCursorResponder()

    public init(name: APSKStateCursorName) {
        self.name = name
        responder.effect = self
    }

    /// The cursor shown over the view in its current state.
    public var currentCursor: NSCursor { isDisabled ? .operationNotAllowed : name.cursor }

    public func attach(to layer: CALayer) {
        guard let view = layer.delegate as? NSView else { return }
        hostView = view
        let area = NSTrackingArea(rect: .zero, options: [.cursorUpdate, .activeInKeyWindow, .inVisibleRect],
                                  owner: responder, userInfo: nil)
        view.addTrackingArea(area)
        trackingArea = area
    }

    public func detach() {
        if let area = trackingArea { hostView?.removeTrackingArea(area) }
        trackingArea = nil
        hostView = nil
    }

    public func apply(state: APSKEffectState) {
        let disabled = state == .disabled
        guard disabled != isDisabled else { return }
        isDisabled = disabled
        // When the pointer is already over the view, show the new cursor now.
        guard let view = hostView, let window = view.window else { return }
        let point = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        if view.bounds.contains(point) { currentCursor.set() }
    }

    /// The cursor never moves, so Reduce Motion changes nothing.
    public func reduceMotionDidChange(on layer: CALayer) {}
}

@_cdecl("apsk_effect_state_cursor_attach")
public func apskEffectStateCursorAttach(_ layerPointer: UnsafeMutableRawPointer, _ cursor: Int32) {
    APSKEffectHost.attach(
        APSKStateCursorEffect(name: APSKStateCursorName(rawValue: cursor) ?? .pointingHand),
        named: "state-cursor",
        to: APSKEffectHost.layer(from: layerPointer)
    )
}
#endif
