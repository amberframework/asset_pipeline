// APSKOverlayRules — the platform-free rules behind the accordion, the toast
// and the share button (wave C6a): which section is open after a click, the
// motion each move takes from the generated tokens, the toast's countdown
// that pauses and resumes, and the share button's phases.
//
// The AppKit views (AppKitLeaves/) and the UIKit views (UIKitLeaves/) draw
// these; this file imports only Foundation and QuartzCore, so the rules are
// the same on both and the tests cover them once.
//
// Threading: every member is used on the main thread.

import Foundation
import QuartzCore

/// The sizes the accordion and the toast share on both platforms.
enum APSKAccordionMetrics {
    static let headerHeight: CGFloat = 32
    static let chevronSize: CGFloat = 14
    static let titleInset: CGFloat = 24
    static let contentIndent: CGFloat = 24
    static let contentTop: CGFloat = 2
    static let contentBottom: CGFloat = 10
}

enum APSKToastMetrics {
    static let cornerRadius: CGFloat = 12
    static let closeHitSize: CGFloat = 44
    static let closeIconSize: CGFloat = 14
    static let closeHoverSize: CGFloat = 30
    static let rise: CGFloat = 8
    static let padding: CGFloat = 14
    static let minHeight: CGFloat = 48
}

/// The one-open rule of `UI::Accordion#open_index_after_header_click`: a
/// click on a closed header opens that section and closes the open one; a
/// click on the open header closes it.
public enum APSKAccordionRule {
    public static func openIndex(afterClickOn index: Int, current: Int?) -> Int? {
        index == current ? nil : index
    }

    /// The chevron's turn: 0 pointing at the trailing edge (closed), a
    /// quarter turn pointing down (open). On macOS the layer's y axis points
    /// up, so the quarter turn is clockwise there and the sign flips.
    public static func chevronAngle(isOpen: Bool, yAxisPointsUp: Bool) -> CGFloat {
        guard isOpen else { return 0 }
        return yAxisPointsUp ? -CGFloat.pi / 2 : CGFloat.pi / 2
    }
}

/// How one move animates: a spring, a curve over a duration, or the Reduce
/// Motion cross-fade.
public enum APSKOverlayMotion: Equatable {
    case spring(APSKMotionSpring)
    case curve(APSKMotionCurve, TimeInterval)
    case crossFade(TimeInterval)

    /// The accordion's section height and chevron move on `spring-smooth`;
    /// under Reduce Motion the change is a 100 ms cross-fade.
    public static func accordion(reduceMotion: Bool) -> APSKOverlayMotion {
        reduceMotion ? .crossFade(AssetPipelineMotion.durationReducedMotion) : .spring(AssetPipelineMotion.springSmooth)
    }

    /// The toast comes in on `spring-snappy` (opacity plus an 8-point rise).
    public static func toastEnter(reduceMotion: Bool) -> APSKOverlayMotion {
        reduceMotion ? .crossFade(AssetPipelineMotion.durationReducedMotion) : .spring(AssetPipelineMotion.springSnappy)
    }

    /// The toast leaves on `ease-in` over `duration-fast`.
    public static func toastExit(reduceMotion: Bool) -> APSKOverlayMotion {
        reduceMotion
            ? .crossFade(AssetPipelineMotion.durationReducedMotion)
            : .curve(AssetPipelineMotion.easeIn, AssetPipelineMotion.durationFast)
    }

    /// Whether the move travels (a rise or a height change) or only fades.
    public var moves: Bool {
        if case .crossFade = self { return false }
        return true
    }

    /// How long the move plays on the render server.
    public var duration: TimeInterval {
        switch self {
        case .spring(let spring): return spring.settleDuration
        case .curve(_, let duration): return duration
        case .crossFade(let duration): return duration
        }
    }

    /// One Core Animation animation for `keyPath` from `from` to `to`. The
    /// caller sets the model value to `to` in the same transaction, so the
    /// render server plays the motion and the main thread does no more work.
    public func animation(keyPath: String, from: Any?, to: Any?) -> CABasicAnimation {
        let animation: CABasicAnimation
        switch self {
        case .spring(let spring):
            // The token settle time (within 0.1 %), not Core Animation’s own
            // `settlingDuration`, which runs much longer (1.265 s for
            // spring-smooth against its 735 ms token). Past the token the
            // spring is within 0.1 % of rest, so ending there shows no snap.
            animation = spring.makeAnimation(keyPath: keyPath)
            animation.duration = spring.settleDuration
        case .curve(let curve, let duration):
            animation = CABasicAnimation(keyPath: keyPath)
            animation.duration = duration
            animation.timingFunction = curve.timingFunction
        case .crossFade(let duration):
            animation = CABasicAnimation(keyPath: keyPath)
            animation.duration = duration
            animation.timingFunction = AssetPipelineMotion.easeStandard.timingFunction
        }
        animation.fromValue = from
        animation.toValue = to
        animation.fillMode = .backwards
        return animation
    }
}

/// The side of its trigger a `UI::Popover` opens on. `UI::Popover#arrow_edge`
/// (0 top, 1 bottom, 2 leading, 3 trailing) names the popover edge its
/// arrow sits on, and that edge faces the trigger, so the popover opens on
/// the opposite side: an arrow on top opens it below the trigger, an arrow
/// on the leading edge opens it on the trailing side. macOS
/// (`apskPopoverEdge`), iOS (`apskUIKitArrowDirection`) and the web
/// (`arrow_side` in src/ui/renderers/web/overlays.cr) all read this one map.
public enum APSKPopoverSide: Equatable {
    case below
    case above
    case trailing
    case leading

    /// The side for a raw `arrow_edge`; anything unknown is the default
    /// `:bottom` arrow, which opens above.
    public static func opening(forArrowEdge raw: Int32) -> APSKPopoverSide {
        switch raw {
        case 0: return .below
        case 2: return .trailing
        case 3: return .leading
        default: return .above
        }
    }

    /// The way the popover's arrow points, toward the trigger, as UIKit
    /// names it (`UIPopoverArrowDirection`): open below and the arrow on
    /// the popover's top edge points up. Leading and trailing are the
    /// left-to-right sides.
    public enum ArrowPointing: Equatable {
        case up, down, left, right
    }

    public var arrowPointing: ArrowPointing {
        switch self {
        case .below: return .up
        case .above: return .down
        case .trailing: return .left
        case .leading: return .right
        }
    }

    /// `arrowPointing` for the layout direction. Leading and trailing are
    /// logical, as on the web, so left and right swap in a right-to-left
    /// layout; up and down stay.
    public func arrowPointing(rightToLeft: Bool) -> ArrowPointing {
        guard rightToLeft else { return arrowPointing }
        switch arrowPointing {
        case .left: return .right
        case .right: return .left
        case let vertical: return vertical
        }
    }
}

/// Why a toast left.
public enum APSKToastExit: Int32 {
    case close = 0
    case action = 1
    case timeout = 2
}

/// The toast's own countdown: one scheduled work item per countdown,
/// canceled when the pointer or the keyboard focus comes inside and
/// scheduled again with the time that was left when both leave. Once the
/// toast leaves (`cancel()`, or the countdown runs out) it is stopped: a
/// pointer or focus leaving afterward schedules nothing until `start()`.
public final class APSKToastCountdown {
    /// The time a fresh countdown runs (`UI::Snackbar#dismiss_after`).
    public let total: TimeInterval
    /// The time left when the countdown is paused or not yet started.
    public private(set) var remaining: TimeInterval
    public private(set) var isRunning = false
    /// True before the first `start()` and after the toast left, until the
    /// next `start()`.
    public private(set) var isStopped = true
    private var isPointerInside = false
    private var isFocusInside = false
    private var startedAt: TimeInterval = 0
    private var workItem: DispatchWorkItem?
    private let clock: () -> TimeInterval
    private let schedule: (TimeInterval, DispatchWorkItem) -> Void
    private let onExpire: () -> Void

    /// `clock` and `schedule` default to the monotonic clock and the main
    /// queue; tests pass their own.
    public init(total: TimeInterval,
                clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                schedule: @escaping (TimeInterval, DispatchWorkItem) -> Void = { delay, item in
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
                },
                onExpire: @escaping () -> Void) {
        self.total = total
        self.remaining = total
        self.clock = clock
        self.schedule = schedule
        self.onExpire = onExpire
    }

    /// Whether the countdown waits for the pointer or focus to leave.
    public var isPaused: Bool { isPointerInside || isFocusInside }

    /// Starts a fresh countdown (the toast was presented).
    public func start() {
        cancelWorkItem()
        isStopped = false
        remaining = total
        resumeIfFree()
    }

    public func setPointerInside(_ inside: Bool) {
        guard inside != isPointerInside else { return }
        isPointerInside = inside
        inside ? pause() : resumeIfFree()
    }

    public func setFocusInside(_ inside: Bool) {
        guard inside != isFocusInside else { return }
        isFocusInside = inside
        inside ? pause() : resumeIfFree()
    }

    /// Stops the countdown for good (the toast left another way).
    public func cancel() {
        cancelWorkItem()
        isStopped = true
    }

    private func cancelWorkItem() {
        workItem?.cancel()
        workItem = nil
        isRunning = false
    }

    private func pause() {
        guard isRunning else { return }
        remaining = max(remaining - (clock() - startedAt), 0)
        cancelWorkItem()
    }

    private func resumeIfFree() {
        guard !isStopped, !isRunning, !isPaused, total > 0 else { return }
        startedAt = clock()
        isRunning = true
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isRunning else { return }
            self.isRunning = false
            self.isStopped = true
            self.workItem = nil
            self.remaining = 0
            self.onExpire()
        }
        workItem = item
        schedule(remaining, item)
    }
}

/// Where assistive focus (VoiceOver) and keyboard focus sit relative to a
/// toast, kept apart so either one inside pauses its countdown. The toast
/// tells it each time a focus moves; it reports the combined answer only
/// when it changes.
public final class APSKToastFocus {
    public private(set) var isAssistiveFocusInside = false
    public private(set) var isKeyboardFocusInside = false
    /// A screen reader that gives the app no signal when its cursor moves
    /// (VoiceOver on macOS) holds the countdown for as long as it runs.
    public private(set) var isScreenReaderHolding = false
    private let onChange: (Bool) -> Void

    /// `onChange` receives true when either focus comes inside and false
    /// when both have left.
    public init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
    }

    /// Whether anything holds the countdown: assistive or keyboard focus
    /// inside, or a running screen reader that holds it.
    public var isInside: Bool { isAssistiveFocusInside || isKeyboardFocusInside || isScreenReaderHolding }

    /// Assistive focus moved to `element`; `parent` walks up from an element
    /// to the view or container that holds it.
    public func assistiveFocusMoved(to element: AnyObject?, container: AnyObject,
                                    parent: (AnyObject) -> AnyObject?) {
        let inside = APSKToastFocus.isElement(element, inside: container, parent: parent)
        update { isAssistiveFocusInside = inside }
    }

    public func keyboardFocusMoved(inside: Bool) {
        update { isKeyboardFocusInside = inside }
    }

    public func screenReaderRunning(_ running: Bool) {
        update { isScreenReaderHolding = running }
    }

    /// Whether `element` is `container` or sits under it.
    public static func isElement(_ element: AnyObject?, inside container: AnyObject,
                                 parent: (AnyObject) -> AnyObject?) -> Bool {
        var current = element
        while let node = current {
            if node === container { return true }
            current = parent(node)
        }
        return false
    }

    private func update(_ change: () -> Void) {
        let before = isInside
        change()
        if isInside != before { onChange(isInside) }
    }
}

/// The share button's look: at rest, busy while the share picker is open,
/// or showing `shared_label` for `hold-success` after the person picked a
/// service. Dismissing the picker returns it to rest with no error look.
public enum APSKSharePhase: Equatable {
    case rest
    case busy
    case shared

    public static var successHold: TimeInterval { AssetPipelineMotion.holdSuccess }
}

/// Moves a set of layers from where they were to where a new layout put
/// them, as additive Core Animation animations: the caller records each
/// layer's geometry, sets the new frames once, and the render server plays
/// the difference. Works the same in flipped and unflipped geometry because
/// it animates only the change.
public struct APSKLayerGeometryMove {
    private struct Snapshot {
        let layer: CALayer
        let position: CGPoint
        let size: CGSize
    }

    private var snapshots: [Snapshot] = []

    public init() {}

    /// Records where `layers` are now, before the new frames are set.
    public mutating func record(_ layers: [CALayer]) {
        snapshots = layers.map { Snapshot(layer: $0, position: $0.position, size: $0.bounds.size) }
    }

    /// Adds one additive animation per changed coordinate. Returns the
    /// number of animations added (0 when nothing moved).
    @discardableResult
    public func play(_ motion: APSKOverlayMotion, key: String) -> Int {
        var added = 0
        for snapshot in snapshots {
            let layer = snapshot.layer
            let deltaY = snapshot.position.y - layer.position.y
            if abs(deltaY) > 0.01 {
                let move = motion.animation(keyPath: "position.y", from: deltaY, to: 0)
                move.isAdditive = true
                layer.add(move, forKey: "\(key).position")
                added += 1
            }
            let deltaHeight = snapshot.size.height - layer.bounds.size.height
            if abs(deltaHeight) > 0.01 {
                let grow = motion.animation(keyPath: "bounds.size.height", from: deltaHeight, to: 0)
                grow.isAdditive = true
                layer.add(grow, forKey: "\(key).height")
                added += 1
            }
        }
        return added
    }

    /// Adds one additive `position` animation per layer that moved, from
    /// the difference between its recorded and current position to zero.
    /// Returns the number of animations added.
    @discardableResult
    public func playPosition(_ motion: APSKOverlayMotion, key: String) -> Int {
        var added = 0
        for snapshot in snapshots {
            let layer = snapshot.layer
            let delta = CGPoint(x: snapshot.position.x - layer.position.x, y: snapshot.position.y - layer.position.y)
            guard abs(delta.x) > 0.01 || abs(delta.y) > 0.01 else { continue }
            let move = motion.animation(keyPath: "position", from: APSKLayerGeometryMove.value(delta),
                                        to: APSKLayerGeometryMove.value(.zero))
            move.isAdditive = true
            layer.add(move, forKey: "\(key).position")
            added += 1
        }
        return added
    }

    private static func value(_ point: CGPoint) -> NSValue {
        #if os(macOS)
        return NSValue(point: point)
        #else
        return NSValue(cgPoint: point)
        #endif
    }
}

/// The views that move when a view changes height inside nested stacks, so
/// they can glide with it (the accordion's sections on both platforms).
/// At each level up from the view, it takes the views laid out after the
/// child on the path: the arranged views after it in a stack view, else the
/// later subviews. A section that grows inside a card inside a column moves
/// the views after the card in the column as well as the views after it in
/// the card.
///
/// The walk stops below a scroll view, whose document grows while nothing
/// after it moves, and at the root (a window's content view, a view
/// controller's view), which is the last level it takes. The view types
/// come in through closures, so AppKit and UIKit share it and the tests
/// cover it with plain objects.
public enum APSKFollowingViews {
    public struct Walk<Node: AnyObject> {
        /// The views after the path at every level, nearest level first.
        public let views: [Node]
        /// The highest container walked; laying it out once places every
        /// view in `views`. Nil when the view has no container.
        public let top: Node?
    }

    public static func walk<Node: AnyObject>(from start: Node,
                                             parent: (Node) -> Node?,
                                             orderedChildren: (Node) -> [Node],
                                             isHidden: (Node) -> Bool,
                                             isScrollContainer: (Node) -> Bool,
                                             isRoot: (Node) -> Bool) -> Walk<Node> {
        var views: [Node] = []
        var top: Node?
        var child = start
        while let container = parent(child), !isScrollContainer(container) {
            let order = orderedChildren(container)
            if let index = order.firstIndex(where: { $0 === child }) {
                views += order[(index + 1)...].filter { !isHidden($0) }
            }
            top = container
            if isRoot(container) { break }
            child = container
        }
        return Walk(views: views, top: top)
    }
}

/// What an entry point that acts as the person would (`apsk_accordion_click_header`,
/// `apsk_toast_present`, `apsk_toast_leave`) did, so a caller such as the
/// tap-latency lane can tell a driven view from a call that did nothing.
public enum APSKDriveStatus: Int32 {
    /// The view was the expected kind and its state changed.
    case drove = 1
    /// The view was another kind; nothing happened.
    case wrongView = 0
    /// The view was the expected kind, but the call changed nothing (an
    /// index past the last section, a toast already shown or already gone).
    case unchanged = -1

    /// The status of a call on the expected kind of view.
    public static func of(changed: Bool) -> APSKDriveStatus { changed ? .drove : .unchanged }
}
