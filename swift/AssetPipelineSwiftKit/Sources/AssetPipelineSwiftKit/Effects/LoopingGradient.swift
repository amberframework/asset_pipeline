// LoopingGradient — the busy indicators' shared loop machinery
// (`APSKBusyLoop`), and the two gradient loops: the skeleton shimmer
// (`APSKSweepingShimmer`, survey row 18) and the thinking bar's flowing
// gradient (`APSKFlowingGradient`, survey row 66).
//
// Every loop is a repeating Core Animation animation that the render server
// plays; nothing here runs per frame. The only main-thread work is starting
// and stopping a loop, plus one scheduled stop when a busy loop must stay up
// for `hold-busy-min`.

import Foundation
import QuartzCore

/// Starts and stops one effect's looping animations.
///
/// - Reduce Motion: a loop does not start, unless it is a spinner
///   (`continuesUnderReduceMotion`), which keeps turning (design guide 1.6).
/// - `.whileShown` loops start when the effect is attached.
/// - `.whileBusy` loops start when the control reports `.busy`, and stop on
///   rest, success, error, revert or disabled; a loop that has run for less
///   than `holdBusyMin` stops once it has, so a busy look never flashes.
public final class APSKBusyLoop {
    /// When the loop runs. The raw values are shared with Crystal
    /// (`UI::Effects::LoopTrigger`).
    public enum Trigger: Int32 {
        case whileShown = 0
        case whileBusy = 1
    }

    public let trigger: Trigger
    public let holdBusyMin: CFTimeInterval
    public let continuesUnderReduceMotion: Bool
    public private(set) var isRunning = false
    /// Whether a stop is waiting for `holdBusyMin` to pass.
    public var hasPendingStop: Bool { pendingStop != nil }

    private let startAnimations: () -> Void
    private let stopAnimations: () -> Void
    private var startedAt: CFTimeInterval = 0
    private var pendingStop: DispatchWorkItem?

    /// The clock the hold is measured on. Tests replace it.
    var clock: () -> CFTimeInterval = { CACurrentMediaTime() }
    /// Runs `work` after `delay` seconds on the main queue. Tests replace it.
    var scheduleAfter: (CFTimeInterval, DispatchWorkItem) -> Void = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    public init(
        trigger: Trigger,
        holdBusyMin: CFTimeInterval,
        continuesUnderReduceMotion: Bool = false,
        start: @escaping () -> Void,
        stop: @escaping () -> Void
    ) {
        self.trigger = trigger
        self.holdBusyMin = holdBusyMin
        self.continuesUnderReduceMotion = continuesUnderReduceMotion
        self.startAnimations = start
        self.stopAnimations = stop
    }

    /// Whether Reduce Motion keeps this loop from starting.
    public var isHeldStillByReduceMotion: Bool {
        APSKEffectEnvironment.isReduceMotionOn && !continuesUnderReduceMotion
    }

    /// Call from the effect's `attach(to:)`, once its layers are in place.
    public func attached() {
        if trigger == .whileShown { startIfAllowed() }
    }

    /// Call from the effect's `apply(state:)`.
    public func apply(state: APSKEffectState) {
        guard trigger == .whileBusy else { return }
        switch state {
        case .busy:
            cancelPendingStop()
            startIfAllowed()
        case .rest, .success, .error, .revert, .disabled:
            stopAfterHold()
        case .hover, .pressed, .focus, .pending:
            break
        }
    }

    /// Call from the effect's `detach()`: stops at once.
    public func detached() {
        cancelPendingStop()
        if isRunning { stopAnimations() }
        isRunning = false
    }

    private func startIfAllowed() {
        guard !isRunning, !isHeldStillByReduceMotion else { return }
        startAnimations()
        isRunning = true
        startedAt = clock()
    }

    private func stopAfterHold() {
        guard isRunning, pendingStop == nil else { return }
        let remaining = startedAt + holdBusyMin - clock()
        if remaining <= 0 {
            stopNow()
            return
        }
        let work = DispatchWorkItem { [weak self] in
            self?.pendingStop = nil
            self?.stopNow()
        }
        pendingStop = work
        scheduleAfter(remaining, work)
    }

    private func stopNow() {
        guard isRunning else { return }
        stopAnimations()
        isRunning = false
    }

    private func cancelPendingStop() {
        pendingStop?.cancel()
        pendingStop = nil
    }

    /// A linear animation on `keyPath` that repeats for as long as it is on
    /// the layer, and is kept when the app goes to the background.
    public static func repeating(
        _ keyPath: String,
        from: Any,
        to: Any,
        duration: CFTimeInterval,
        timing: CAMediaTimingFunction = CAMediaTimingFunction(name: .linear)
    ) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.timingFunction = timing
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        return animation
    }

    /// A group of `animations` that repeats every `duration` seconds.
    public static func repeatingGroup(_ animations: [CAAnimation], duration: CFTimeInterval) -> CAAnimationGroup {
        let group = CAAnimationGroup()
        group.animations = animations
        group.duration = duration
        group.repeatCount = .infinity
        group.isRemovedOnCompletion = false
        return group
    }
}

/// An effect whose motion is an `APSKBusyLoop`. Specs and the gates read
/// its state through `apsk_effect_busy_loop_state`.
public protocol APSKBusyLoopEffect: APSKEffect {
    var loop: APSKBusyLoop? { get }
}

/// A clip layer that takes its host's corner radius, so an effect's layers
/// stay inside the control's outline.
func apskClipLayer(matching host: CALayer) -> CALayer {
    let clip = CALayer()
    APSKEffectLayers.disableImplicitAnimations(on: clip)
    clip.masksToBounds = true
    clip.cornerRadius = host.cornerRadius
    if #available(macOS 10.15, iOS 13.0, *) {
        clip.cornerCurve = host.cornerCurve
    }
    return clip
}

// MARK: - Sweeping shimmer (survey row 18)

/// A light band that sweeps across the host on a loop. The band is a
/// gradient whose end points move from one band-width left of the host to
/// one band-width past it, so the motion does not depend on the host's size.
public final class APSKSweepingShimmer: APSKBusyLoopEffect {
    public static let animationKey = "apsk.sweeping-shimmer"

    public let period: CFTimeInterval
    public let bandWidthFraction: Double
    public private(set) var loop: APSKBusyLoop?
    public private(set) var bandLayer: CAGradientLayer?

    private let trigger: APSKBusyLoop.Trigger
    private let holdBusyMin: CFTimeInterval
    private let clipFollower = APSKEffectLayerFollower()
    private let bandFollower = APSKEffectLayerFollower()

    public init(period: CFTimeInterval, bandWidthFraction: Double, trigger: APSKBusyLoop.Trigger, holdBusyMin: CFTimeInterval) {
        self.period = period
        self.bandWidthFraction = bandWidthFraction
        self.trigger = trigger
        self.holdBusyMin = holdBusyMin
    }

    public func attach(to layer: CALayer) {
        let clip = apskClipLayer(matching: layer)
        let half = bandWidthFraction / 2
        let highlight = CGColor(gray: 1, alpha: 0.32)
        let clear = CGColor(gray: 1, alpha: 0)
        let band = APSKEffectLayers.gradientLayer(
            colors: [clear, highlight, clear],
            locations: [0.5 - half, 0.5, 0.5 + half],
            startPoint: CGPoint(x: -1, y: 0.5),
            endPoint: CGPoint(x: 0, y: 0.5)
        )
        band.isHidden = true
        clipFollower.add(clip, to: layer)
        bandFollower.add(band, to: clip)
        bandLayer = band

        let period = self.period
        let loop = APSKBusyLoop(
            trigger: trigger,
            holdBusyMin: holdBusyMin,
            start: { [weak band] in
                guard let band else { return }
                band.isHidden = false
                let start = APSKBusyLoop.repeating("startPoint", from: CGPoint(x: -1, y: 0.5), to: CGPoint(x: 1, y: 0.5), duration: period)
                let end = APSKBusyLoop.repeating("endPoint", from: CGPoint(x: 0, y: 0.5), to: CGPoint(x: 2, y: 0.5), duration: period)
                band.add(APSKBusyLoop.repeatingGroup([start, end], duration: period), forKey: APSKSweepingShimmer.animationKey)
            },
            stop: { [weak band] in
                band?.removeAnimation(forKey: APSKSweepingShimmer.animationKey)
                band?.isHidden = true
            }
        )
        self.loop = loop
        loop.attached()
    }

    public func detach() {
        loop?.detached()
        loop = nil
        bandFollower.removeAll()
        clipFollower.removeAll()
        bandLayer = nil
    }

    public func apply(state: APSKEffectState) {
        loop?.apply(state: state)
    }
}

// MARK: - Flowing gradient (survey row 66)

/// A multicolor gradient flowing along the host, with feathered ends. The
/// gradient holds its colors twice (and the first again at the end), spread
/// over six host widths; it slides three host widths per period, which
/// brings the same colors back under the host, so the loop has no seam.
public final class APSKFlowingGradient: APSKBusyLoopEffect {
    public static let animationKey = "apsk.flowing-gradient"

    public let period: CFTimeInterval
    public let colors: [CGColor]
    public private(set) var loop: APSKBusyLoop?
    public private(set) var gradientLayer: CAGradientLayer?

    private let trigger: APSKBusyLoop.Trigger
    private let holdBusyMin: CFTimeInterval
    private let clipFollower = APSKEffectLayerFollower()
    private let gradientFollower = APSKEffectLayerFollower()
    private var featherMask: CAGradientLayer?

    public init(period: CFTimeInterval, colors: [CGColor], trigger: APSKBusyLoop.Trigger, holdBusyMin: CFTimeInterval) {
        self.period = period
        self.colors = colors
        self.trigger = trigger
        self.holdBusyMin = holdBusyMin
    }

    /// The gradient's stops: the colors twice, then the first again.
    var repeatedColors: [CGColor] {
        guard let first = colors.first else { return [] }
        return colors + colors + [first]
    }

    public func attach(to layer: CALayer) {
        let clip = apskClipLayer(matching: layer)
        let stops = repeatedColors
        let locations = stops.indices.map { Double($0) / Double(max(stops.count - 1, 1)) }
        let gradient = APSKEffectLayers.gradientLayer(
            colors: stops,
            locations: locations,
            startPoint: CGPoint(x: 0, y: 0.5),
            endPoint: CGPoint(x: 6, y: 0.5)
        )
        let black = CGColor(gray: 0, alpha: 1)
        let clear = CGColor(gray: 0, alpha: 0)
        let mask = APSKEffectLayers.gradientLayer(colors: [clear, black, black, clear], locations: [0, 0.15, 0.85, 1])
        clip.mask = mask
        featherMask = mask
        clipFollower.onResize = { [weak mask] bounds in
            mask?.frame = CGRect(origin: .zero, size: bounds.size)
        }
        clipFollower.add(clip, to: layer)
        gradientFollower.add(gradient, to: clip)
        gradientLayer = gradient

        let period = self.period
        let loop = APSKBusyLoop(
            trigger: trigger,
            holdBusyMin: holdBusyMin,
            start: { [weak gradient] in
                let start = APSKBusyLoop.repeating("startPoint", from: CGPoint(x: 0, y: 0.5), to: CGPoint(x: -3, y: 0.5), duration: period)
                let end = APSKBusyLoop.repeating("endPoint", from: CGPoint(x: 6, y: 0.5), to: CGPoint(x: 3, y: 0.5), duration: period)
                gradient?.add(APSKBusyLoop.repeatingGroup([start, end], duration: period), forKey: APSKFlowingGradient.animationKey)
            },
            stop: { [weak gradient] in
                gradient?.removeAnimation(forKey: APSKFlowingGradient.animationKey)
            }
        )
        self.loop = loop
        loop.attached()
    }

    public func detach() {
        loop?.detached()
        loop = nil
        gradientFollower.removeAll()
        clipFollower.onResize = nil
        clipFollower.removeAll()
        featherMask = nil
        gradientLayer = nil
    }

    public func apply(state: APSKEffectState) {
        loop?.apply(state: state)
    }
}

// MARK: - @_cdecl entry points

/// Attaches the sweeping shimmer. Main thread only.
@_cdecl("apsk_effect_sweeping_shimmer_attach")
public func apskEffectSweepingShimmerAttach(
    _ layerPointer: UnsafeMutableRawPointer,
    _ period: Double,
    _ bandWidthFraction: Double,
    _ rawTrigger: Int32,
    _ holdBusyMin: Double
) {
    let effect = APSKSweepingShimmer(
        period: period,
        bandWidthFraction: bandWidthFraction,
        trigger: APSKBusyLoop.Trigger(rawValue: rawTrigger) ?? .whileShown,
        holdBusyMin: holdBusyMin
    )
    APSKEffectHost.attach(effect, named: "sweeping-shimmer", to: APSKEffectHost.layer(from: layerPointer))
}

/// Attaches the flowing gradient. `rgbaComponents` holds `colorCount`
/// colors as red, green, blue and alpha, 0 to 1. Main thread only.
@_cdecl("apsk_effect_flowing_gradient_attach")
public func apskEffectFlowingGradientAttach(
    _ layerPointer: UnsafeMutableRawPointer,
    _ period: Double,
    _ rgbaComponents: UnsafePointer<Double>,
    _ colorCount: Int32,
    _ rawTrigger: Int32,
    _ holdBusyMin: Double
) {
    let colors = (0..<Int(colorCount)).map { index -> CGColor in
        let base = index * 4
        return CGColor(
            red: CGFloat(rgbaComponents[base]),
            green: CGFloat(rgbaComponents[base + 1]),
            blue: CGFloat(rgbaComponents[base + 2]),
            alpha: CGFloat(rgbaComponents[base + 3])
        )
    }
    let effect = APSKFlowingGradient(
        period: period,
        colors: colors,
        trigger: APSKBusyLoop.Trigger(rawValue: rawTrigger) ?? .whileShown,
        holdBusyMin: holdBusyMin
    )
    APSKEffectHost.attach(effect, named: "flowing-gradient", to: APSKEffectHost.layer(from: layerPointer))
}

/// 1 when the loop of the busy-indicator effect named `cName` on the layer
/// is running, 0 when it is stopped, -1 when no such effect is attached.
/// Main thread only; used by specs and the gates.
@_cdecl("apsk_effect_busy_loop_state")
public func apskEffectBusyLoopState(_ layerPointer: UnsafeMutableRawPointer, _ cName: UnsafePointer<CChar>) -> Int32 {
    let layer = APSKEffectHost.layer(from: layerPointer)
    guard let effect = APSKEffectHost.effect(named: String(cString: cName), on: layer) as? APSKBusyLoopEffect,
          let loop = effect.loop else { return -1 }
    return loop.isRunning ? 1 : 0
}

/// Forces Reduce Motion on (1) or off (0) for every effect, or goes back to
/// the platform setting (-1). For the catalog's capture tool and specs; an
/// app never calls it. Main thread only.
@_cdecl("apsk_effect_override_reduce_motion")
public func apskEffectOverrideReduceMotion(_ mode: Int32) {
    APSKEffectEnvironment.reduceMotionOverride = mode < 0 ? nil : mode == 1
}
