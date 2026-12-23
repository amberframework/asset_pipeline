// APSKSurfaceInteraction — a view's hover, press and preview looks
// (`UI::View#interaction_feedback`, `#preview_state`, and a button's
// `hovered_surface_style` and `pressed_surface_style`).
//
// It is an effect on the layer that holds the view's surface
// (`SurfaceStyle.swift`), so it hears the control's hover, press and
// disabled flags the way every effect does (`APSKEffectHost`). On each
// change it picks the phase to show and sets plain properties:
//
//   - the face: the resting, hovered and pressed faces are separate
//     containers, drawn and laid out once when the view mounts; a phase
//     hides one and shows another. Nothing is drawn or laid out per change.
//   - a tint over the resting face when the phase has no face of its own:
//     a faint tint for hover, a light shade for a press on a surfaced view;
//   - the feedback: Sink moves the content down a point while pressed,
//     Lift raises it two points over a soft shadow while hovered, Edge shows
//     a two-point accent bar on the leading edge;
//   - a focus ring for a Focus preview.
//
// The shown phase is the preview state when one is set, else rest for a
// disabled control, else pressed, else hover, else rest. Every change is
// made with implicit animations off, inside the control's own transaction,
// so a press shows in the frame of the mouse-down and nothing waits on the
// main thread. Under Reduce Motion nothing moves.
//
// The tint, bar, shadow and ring layers are made the first time a phase
// needs them, and sized only when the host's bounds change.
//
// Feedback moves the content through the host's `sublayerTransform`, as
// `APSKPressSqueeze` scales it; a view carries one or the other.
//
// Foundation and QuartzCore only, like the rest of `Effects/`.

import Foundation
import QuartzCore

public final class APSKSurfaceInteraction: APSKEffect {
    public static let effectName = "surface-interaction"

    /// `UI::InteractionFeedback`, by raw value.
    public enum Feedback: Int32 {
        case none = 0
        case sink = 1
        case lift = 2
        case edge = 3
    }

    /// `UI::PreviewState`, by raw value; also the phase shown.
    public enum Phase: Int32 {
        case rest = 0
        case hover = 1
        case pressed = 2
        case focus = 3
    }

    static let hoverTintAlpha: CGFloat = 0.035
    static let pressedShadeAlpha: CGFloat = 0.1
    static let edgeBarWidth: CGFloat = 2
    static let edgeBarInset: CGFloat = 4
    static let focusRingWidth: CGFloat = 2
    static let focusRingOutset: CGFloat = 3

    public private(set) var feedback: Feedback
    /// The forced phase (`UI::PreviewState`); nil follows the control.
    public private(set) var previewPhase: Phase?
    /// The app disabled the control: it rests whatever the pointer does.
    public var isDisabled: Bool { didSet { refresh() } }
    /// Pressed as the mouse-down relay saw it, for a control that does not
    /// report its own press (a SwiftUI-hosted one).
    public private(set) var isRelayPressed = false

    public private(set) weak var hostLayer: CALayer?
    public private(set) var shownPhase: Phase = .rest
    public private(set) var shownFace: APSKSurfaceStyle.Face = .resting
    /// How far the content is moved down, in points (negative is up).
    public private(set) var contentOffset: CGFloat = 0

    private(set) var tint: CALayer?
    private(set) var edgeBar: CALayer?
    private(set) var liftShadow: CALayer?
    private(set) var focusRing: CAShapeLayer?
    private var boundsObservation: NSKeyValueObservation?
    private var movesContent = false

    public init(feedback: Feedback, previewPhase: Phase?, isDisabled: Bool) {
        self.feedback = feedback
        self.previewPhase = previewPhase
        self.isDisabled = isDisabled
    }

    public func attach(to layer: CALayer) {
        hostLayer = layer
        boundsObservation = layer.observe(\.bounds, options: [.new]) { [weak self] _, _ in self?.layout() }
        refresh()
    }

    public func detach() {
        boundsObservation?.invalidate()
        boundsObservation = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [tint, edgeBar, liftShadow, focusRing] as [CALayer?] { layer?.removeFromSuperlayer() }
        if let host = hostLayer {
            if movesContent { host.sublayerTransform = CATransform3DIdentity }
            showFace(.resting, on: host)
        }
        CATransaction.commit()
        tint = nil
        edgeBar = nil
        liftShadow = nil
        focusRing = nil
        movesContent = false
        hostLayer = nil
    }

    public func apply(state: APSKEffectState) {
        refresh()
    }

    /// New inputs for the look in place (a patch that changed only the
    /// feedback, the preview state or whether the control is enabled): the
    /// faces, the layers already made and a press under way all stay.
    public func update(feedback: Feedback, previewPhase: Phase?, isDisabled: Bool) {
        self.feedback = feedback
        self.previewPhase = previewPhase
        // Set without the observer, then one refresh.
        if self.isDisabled != isDisabled {
            self.isDisabled = isDisabled
        } else {
            refresh()
        }
    }

    /// The mouse-down relay's word on a press (`AppKitSurfaceInteraction.swift`).
    public func setRelayPressed(_ pressed: Bool) {
        guard pressed != isRelayPressed else { return }
        isRelayPressed = pressed
        refresh()
    }

    /// The phase the control shows for its flags now (precedence in the
    /// file header).
    func resolvePhase() -> Phase {
        if let previewPhase { return previewPhase }
        guard let host = hostLayer else { return .rest }
        let flags = APSKEffectHost.controlState(on: host)
        if isDisabled || flags.isDisabled { return .rest }
        if flags.isPressed || isRelayPressed { return .pressed }
        if flags.isHovered { return .hover }
        return .rest
    }

    func refresh() {
        guard let host = hostLayer else { return }
        let phase = resolvePhase()
        let hasRestingFace = Self.hasFace(.resting, on: host)
        let face: APSKSurfaceStyle.Face
        switch phase {
        case .pressed where Self.hasFace(.pressed, on: host): face = .pressed
        case .hover where Self.hasFace(.hovered, on: host): face = .hovered
        default: face = .resting
        }
        let isPreviewPressed = previewPhase == .pressed
        let reduceMotion = APSKEffectEnvironment.isReduceMotionOn

        var offset: CGFloat = 0
        switch feedback {
        case .sink: if phase == .pressed { offset = 1 }
        case .lift: if phase == .hover { offset = -2 } else if isPreviewPressed { offset = 1 }
        case .edge: if isPreviewPressed { offset = 1 }
        case .none: break
        }
        if reduceMotion { offset = 0 }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shownPhase = phase
        showFace(face, on: host)
        shownFace = face

        // A phase with no face of its own tints the resting face.
        if phase == .hover && face != .hovered {
            tintLayer(on: host).backgroundColor = CGColor(gray: APSKEffectPlatformColors.isDarkAppearance() ? 1 : 0,
                                                          alpha: Self.hoverTintAlpha)
            tint?.isHidden = false
        } else if phase == .pressed && face != .pressed && hasRestingFace {
            tintLayer(on: host).backgroundColor = CGColor(gray: 0, alpha: Self.pressedShadeAlpha)
            tint?.isHidden = false
        } else {
            tint?.isHidden = true
        }

        let showsEdge = feedback == .edge && (phase == .hover || isPreviewPressed || phase == .focus)
        if showsEdge {
            edgeBarLayer(on: host).backgroundColor = APSKEffectPlatformColors.accent()
            edgeBar?.isHidden = false
        } else {
            edgeBar?.isHidden = true
        }

        if feedback == .lift && (phase == .hover || isPreviewPressed) {
            let shadow = liftShadowLayer(on: host)
            let hovered = phase == .hover
            shadow.shadowOpacity = 0.16
            shadow.shadowRadius = hovered ? 7 / 2 : 5 / 2
            let drop: CGFloat = hovered ? 3 : 1
            shadow.shadowOffset = CGSize(width: 0, height: APSKEffectGeometry.isYDown(in: host) ? drop : -drop)
            shadow.isHidden = false
        } else {
            liftShadow?.isHidden = true
        }

        if phase == .focus && feedback != .edge {
            focusRingLayer(on: host).strokeColor = APSKEffectPlatformColors.accent()
            focusRing?.isHidden = false
        } else {
            focusRing?.isHidden = true
        }

        if offset != contentOffset {
            contentOffset = offset
            let down = APSKEffectGeometry.isYDown(in: host) ? offset : -offset
            host.sublayerTransform = CATransform3DMakeTranslation(0, down, 0)
            movesContent = true
        }
        CATransaction.commit()
    }

    static func hasFace(_ face: APSKSurfaceStyle.Face, on host: CALayer) -> Bool {
        (APSKSurfaceStyle.style(on: host, face: face, creating: false)?.drawnLayerCount ?? 0) > 0
    }

    private func showFace(_ face: APSKSurfaceStyle.Face, on host: CALayer) {
        for each in APSKSurfaceStyle.Face.allCases {
            APSKSurfaceStyle.style(on: host, face: each, creating: false)?.surface.isHidden = each != face
        }
    }

    // MARK: - Layers, made on first use

    /// Just above the face containers, under the view's own content.
    private func indexAboveFaces(in host: CALayer) -> UInt32 {
        let list = host.sublayers ?? []
        var above = 0
        for face in APSKSurfaceStyle.Face.allCases {
            if let surface = APSKSurfaceStyle.style(on: host, face: face, creating: false)?.surface,
               let index = list.firstIndex(where: { $0 === surface }) {
                above = max(above, index + 1)
            }
        }
        return UInt32(above)
    }

    private func tintLayer(on host: CALayer) -> CALayer {
        if let tint { return tint }
        let layer = CALayer()
        APSKEffectLayers.disableImplicitAnimations(on: layer)
        layer.actions?["backgroundColor"] = NSNull()
        host.insertSublayer(layer, at: indexAboveFaces(in: host))
        tint = layer
        layout()
        return layer
    }

    private func edgeBarLayer(on host: CALayer) -> CALayer {
        if let edgeBar { return edgeBar }
        let layer = CALayer()
        APSKEffectLayers.disableImplicitAnimations(on: layer)
        layer.actions?["backgroundColor"] = NSNull()
        layer.cornerRadius = Self.edgeBarWidth / 2
        host.insertSublayer(layer, at: indexAboveFaces(in: host))
        edgeBar = layer
        layout()
        return layer
    }

    private func liftShadowLayer(on host: CALayer) -> CALayer {
        if let liftShadow { return liftShadow }
        let layer = CALayer()
        APSKEffectLayers.disableImplicitAnimations(on: layer)
        for key in ["shadowOpacity", "shadowRadius", "shadowOffset", "shadowPath"] { layer.actions?[key] = NSNull() }
        layer.shadowColor = CGColor(gray: 0, alpha: 1)
        // Under every face.
        host.insertSublayer(layer, at: 0)
        liftShadow = layer
        layout()
        return layer
    }

    private func focusRingLayer(on host: CALayer) -> CAShapeLayer {
        if let focusRing { return focusRing }
        let layer = CAShapeLayer()
        APSKEffectLayers.disableImplicitAnimations(on: layer)
        layer.actions?["strokeColor"] = NSNull()
        layer.fillColor = nil
        layer.lineWidth = Self.focusRingWidth
        // Over the content, as a focus ring is.
        host.addSublayer(layer)
        focusRing = layer
        layout()
        return layer
    }

    private func layout() {
        guard let host = hostLayer else { return }
        let local = CGRect(origin: .zero, size: host.bounds.size)
        let radius = max(0, min(host.cornerRadius, min(local.width, local.height) / 2))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let tint {
            tint.frame = local
            tint.cornerRadius = radius
            tint.cornerCurve = host.cornerCurve
        }
        if let edgeBar {
            edgeBar.frame = CGRect(x: 0, y: Self.edgeBarInset, width: Self.edgeBarWidth,
                                   height: max(0, local.height - 2 * Self.edgeBarInset))
        }
        if let liftShadow {
            liftShadow.frame = local
            liftShadow.shadowPath = APSKSurfaceDrawing.shapePath(in: local, radius: radius)
        }
        if let focusRing {
            let ring = local.insetBy(dx: -Self.focusRingOutset, dy: -Self.focusRingOutset)
            focusRing.frame = local
            focusRing.path = CGPath(roundedRect: ring, cornerWidth: radius + Self.focusRingOutset,
                                    cornerHeight: radius + Self.focusRingOutset, transform: nil)
        }
        if contentOffset != 0 {
            let down = APSKEffectGeometry.isYDown(in: host) ? contentOffset : -contentOffset
            host.sublayerTransform = CATransform3DMakeTranslation(0, down, 0)
        }
        CATransaction.commit()
    }
}
