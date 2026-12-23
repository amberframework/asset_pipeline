// ActionPhase — the native half of the interaction contract for controls
// whose Crystal side has an `action:` (UI::Button, UI::IconButton,
// UI::Toggle).
//
// The toolkit draws hover, focus and pressed. This file owns the phases
// that follow the touch-up, so they appear on time even when Crystal is
// slow to answer:
//
//   idle     the control at rest
//   pending  touch-up seen; Crystal has the tap. Nothing new is drawn yet,
//            and further taps on this control are dropped.
//   busy     still pending `delay-busy` (80 ms) after touch-up (this file's
//            own timer), and on screen for at least `hold-busy-min` (300 ms):
//            a spinner replaces the label, which stays hidden underneath so
//            the control keeps its size, and the control is disabled.
//            Assistive technology hears "Busy".
//   success  Crystal reported `UI::ActionOutcome::Success`: a check mark
//            replaces the label for `hold-success` (1 s), then the control
//            is idle.
//   error    Crystal reported `UI::ActionOutcome::Failure`: the label comes
//            back, the message shows under the control and is announced,
//            and the control takes taps again.
//
// A control only enters these phases once Crystal has called
// `apsk_action_enable` on its state handle; controls wired with a plain
// `on_tap` keep firing on every tap and never pend.
//
// The times are the design guide's motion tokens (Tokens/AssetPipelineMotion.swift,
// generated from `UI::DesignTokens::MotionScale`). Each phase change is also
// sent to the effects attached to the control (`effectStates`,
// StateCarriers.swift), in the same Core Animation transaction.
//
// Threading: every member is used on the main thread. The `@_cdecl`
// entry points hop to the main queue when called from elsewhere.

import SwiftUI
import Foundation
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// The phase a control is in. The raw values are part of the C ABI
/// (`apsk_action_phase`).
public enum APSKActionPhaseKind: Int32 {
    case idle = 0
    case pending = 1
    case busy = 2
    case success = 3
    case error = 4
}

/// How Crystal's outcome ends an action. The raw values are part of the C
/// ABI (`apsk_action_finish`) and match `UI::ActionOutcome#native_kind`.
public enum APSKActionOutcomeKind: Int32 {
    case success = 0
    case failure = 1
    case changed = 2
}

/// A reactive-state object whose facade runs the action contract.
public protocol APSKActionPhaseCarrier: AnyObject {
    var actionPhase: APSKActionPhaseState { get }
}

public final class APSKActionPhaseState: ObservableObject {
    /// How long a control stays pending before it shows busy (`delay-busy`).
    /// SwiftUI commits the change in the next frame, so the busy look is on
    /// screen 95 to 115 ms after touch-up (the lane gates it at 120 ms).
    public static let busyDelay = interval(AssetPipelineMotion.delayBusy)
    /// The shortest time busy stays on screen once shown (`hold-busy-min`),
    /// so a quick action never flashes the spinner (design guide, 1.3).
    public static let busyMinimumHoldNanoseconds = UInt64((AssetPipelineMotion.holdBusyMin * 1_000_000_000).rounded())
    /// How long the success look holds before the control is idle again
    /// (`hold-success`).
    public static let successHold = interval(AssetPipelineMotion.holdSuccess)

    static func interval(_ seconds: TimeInterval) -> DispatchTimeInterval {
        .nanoseconds(Int((seconds * 1_000_000_000).rounded()))
    }

    @Published public private(set) var phase: APSKActionPhaseKind = .idle {
        // Effects take the new phase before the AppKit look draws it (the
        // look listens to `$phase`, which sends before the value is stored),
        // so a revert sent from the look follows the phase it belongs to.
        willSet { effectStates.setActionPhase(APSKEffectActionPhase(newValue)) }
        didSet {
            if phase == .busy && oldValue != .busy { markBusyShownAtCommit() }
        }
    }
    /// The error text under the control (error phase only).
    @Published public private(set) var message: String? = nil
    /// How far a long action has got (0 to 1), when it reports it; shown
    /// as a bar under the control while busy.
    @Published public private(set) var progress: Double? = nil

    /// The effects attached to the control follow its state through this
    /// list (StateCarriers.swift).
    public let effectStates = APSKEffectStateObservers()

    /// When busy last went on screen (for the `hold-busy-min` floor): the
    /// end of the main-thread pass that committed it, so the floor is held
    /// on screen, not from the model change.
    private var busyShownAt: DispatchTime? = nil
    private var busyGeneration = 0

    /// Stamps `busyShownAt` when the current pass ends (after Core
    /// Animation's commit observer); until then it holds the change time.
    private func markBusyShownAtCommit() {
        busyShownAt = DispatchTime.now()
        busyGeneration += 1
        let stampedFor = busyGeneration
        // Core Animation commits at kCFRunLoopBeforeWaiting with order
        // 2000000; this one-shot observer runs right after it.
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false, 2_000_001) { [weak self] _, _ in
            guard let self, self.busyGeneration == stampedFor, self.phase == .busy else { return }
            self.busyShownAt = DispatchTime.now()
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    /// Set by `apsk_action_enable` once Crystal wired an action.
    @Published public var runsActions = false

    /// Bumped on every begin and finish, so a timer armed for an earlier
    /// action never changes a later one.
    private var generation = 0
    private var phaseTimer: DispatchSourceTimer?

    public init() {}

    /// Called at touch-up, before the tap is handed to Crystal. Returns
    /// false while an action is pending or busy: the caller drops the tap,
    /// so a second tap never starts a second action.
    public func begin() -> Bool {
        begin(schedulingBusyWith: arm)
    }

    func begin(schedulingBusyWith schedule: (DispatchTimeInterval, @escaping () -> Void) -> Void) -> Bool {
        guard runsActions else { return true }
        if phase == .pending || phase == .busy { return false }
        generation += 1
        let armedFor = generation
        phase = .pending
        message = nil
        progress = nil
        schedule(Self.busyDelay) { [weak self] in
            guard let self, self.generation == armedFor, self.phase == .pending else { return }
            self.phase = .busy
            APSKAnnounce.post("Busy")
        }
        return true
    }

    /// Applies Crystal's outcome. A finish with no action pending (the
    /// control was rebuilt, or Crystal answered twice) still lands: the
    /// outcome is what the person should see. While busy has been on screen
    /// for less than `hold-busy-min`, the outcome waits out the rest.
    public func finish(_ kind: APSKActionOutcomeKind, message newMessage: String?) {
        generation += 1
        phaseTimer?.cancel()
        phaseTimer = nil
        if phase == .busy, let shownAt = busyShownAt {
            let heldNanoseconds = DispatchTime.now().uptimeNanoseconds &- shownAt.uptimeNanoseconds
            let floorNanoseconds = Self.busyMinimumHoldNanoseconds
            if heldNanoseconds < floorNanoseconds {
                let armedFor = generation
                arm(after: .nanoseconds(Int(floorNanoseconds - heldNanoseconds))) { [weak self] in
                    guard let self, self.generation == armedFor else { return }
                    self.showOutcome(kind, message: newMessage)
                }
                return
            }
        }
        showOutcome(kind, message: newMessage)
    }

    private func showOutcome(_ kind: APSKActionOutcomeKind, message newMessage: String?) {
        progress = nil
        switch kind {
        case .success:
            phase = .success
            message = nil
            let text = newMessage.flatMap { $0.isEmpty ? nil : $0 } ?? "Done"
            APSKAnnounce.post(text)
            let armedFor = generation
            arm(after: Self.successHold) { [weak self] in
                guard let self, self.generation == armedFor, self.phase == .success else { return }
                self.phase = .idle
            }
        case .failure:
            phase = .error
            let text = newMessage.flatMap { $0.isEmpty ? nil : $0 } ?? "Something went wrong"
            message = text
            APSKAnnounce.post(text)
        case .changed:
            phase = .idle
            message = nil
        }
    }

    /// Puts a control that was rendered while its action runs straight into
    /// busy (the outcome follows through `finish`).
    public func resumeBusy() {
        generation += 1
        phaseTimer?.cancel()
        phaseTimer = nil
        message = nil
        phase = .busy
        // Busy was already on screen on the control this one replaces, so
        // the outcome is not held to the busy floor. Bumping the generation
        // retires the commit observer the phase change just armed.
        busyShownAt = nil
        busyGeneration += 1
    }

    /// Records how far the running action has got. Ignored when no action
    /// is running (a report that arrives after the outcome).
    public func report(progress fraction: Double) {
        guard phase == .pending || phase == .busy else { return }
        progress = min(max(fraction, 0), 1)
    }

    /// A strict one-shot timer on the main queue: the busy look is a
    /// promise to the person (about 100 ms), so it is not coalesced.
    private func arm(after delay: DispatchTimeInterval, _ handler: @escaping () -> Void) {
        phaseTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        timer.schedule(deadline: .now() + delay, leeway: .milliseconds(1))
        timer.setEventHandler(handler: handler)
        phaseTimer = timer
        timer.resume()
    }
}

/// Speaks a short phase change through VoiceOver.
enum APSKAnnounce {
    static func post(_ text: String) {
        #if canImport(UIKit)
        UIAccessibility.post(notification: .announcement, argument: text)
        #elseif canImport(AppKit)
        // No NSApplication (a test bundle, a command-line tool): nothing
        // can be listening.
        guard let app = NSApp else { return }
        let element: Any = app.keyWindow ?? app
        NSAccessibility.post(
            element: element,
            notification: .announcementRequested,
            userInfo: [
                .announcement: text,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
        #endif
    }
}

/// The spinner only runs while visible. The check stays in the same place
/// so SwiftUI can interpolate its stroke from empty to complete.
struct APSKActionMark: View {
    let phase: APSKActionPhaseKind
    let reduced: Bool

    var showsSpinner: Bool { phase == .busy }
    var showsCheck: Bool { phase == .success }
    var spinPeriod: TimeInterval? { showsSpinner && !reduced ? AssetPipelineMotion.loopSpin : nil }
    var checkTrim: CGFloat { reduced || showsCheck ? 1 : 0 }

    var body: some View {
        ZStack {
            if showsSpinner {
                APSKBusyArc(period: spinPeriod)
                    .transition(.opacity)
            }
            Path { path in
                path.move(to: CGPoint(x: 2, y: 8))
                path.addLine(to: CGPoint(x: 6, y: 12))
                path.addLine(to: CGPoint(x: 14, y: 3))
            }
            .trim(from: 0, to: checkTrim)
            .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .opacity(showsCheck ? 1 : 0)
        }
        .frame(width: 16, height: 16)
        .animation(reduced ? APSKDefaultMotion.fade : APSKDefaultMotion.fast, value: phase)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

private struct APSKBusyArc: View {
    let period: TimeInterval?
    @APSKViewState private var spinning = false

    var body: some View {
        let arc = Circle().inset(by: 1).trim(from: 0, to: 0.75)
            .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round))
        if let period {
            arc.rotationEffect(.degrees(spinning ? 360 : 0))
                .onAppear {
                    withAnimation(.linear(duration: period).repeatForever(autoreverses: false)) {
                        spinning = true
                    }
                }
                .onDisappear { spinning = false }
        } else {
            arc
        }
    }
}

/// Wraps a control's label so busy and success cover it in place: the
/// label keeps its layout at zero opacity, and the spinner or check mark
/// sits over it, so the control keeps its size. The control's
/// accessibility label is set explicitly (`apskActionPhase(_:name:)`),
/// since a zero-opacity label is not read.
struct APSKPhasedLabel<Content: View>: View {
    @ObservedObject var actionPhase: APSKActionPhaseState
    @Environment(\.accessibilityReduceMotion) private var reduced
    let content: Content

    init(_ actionPhase: APSKActionPhaseState, @ViewBuilder content: () -> Content) {
        self.actionPhase = actionPhase
        self.content = content()
    }

    var body: some View {
        if actionPhase.runsActions {
            let mark = APSKActionMark(phase: actionPhase.phase, reduced: reduced)
            content
                .opacity(mark.showsSpinner || mark.showsCheck ? 0 : 1)
                // Hide the label as soon as busy starts. A second 150 ms
                // delay would miss the control's busy feedback deadline.
                .transaction { if !reduced && mark.showsSpinner { $0.animation = nil } }
                .overlay { mark }
        } else {
            content
        }
    }
}

extension View {
    /// The control-level half of the contract: disabled while busy, the
    /// control's name (and "busy" while busy) as its accessibility label,
    /// a progress bar for a long action, and the error message under the
    /// control. *name* is the label VoiceOver reads; pass nil to leave the
    /// control's own label alone.
    func apskActionPhase(_ actionPhase: APSKActionPhaseState, name: String?) -> some View {
        modifier(APSKActionPhaseModifier(actionPhase: actionPhase, name: name))
    }
}

private struct APSKActionPhaseModifier: ViewModifier {
    @ObservedObject var actionPhase: APSKActionPhaseState
    let name: String?

    func body(content: Content) -> some View {
        let isBusy = actionPhase.phase == .busy
        // One stable stack, so the control keeps its identity (and its
        // pressed and focus state) when the message comes and goes.
        VStack(alignment: .leading, spacing: 4) {
            content
                .disabled(isBusy)
                .modifier(APSKBusyName(name: name, isBusy: isBusy))
                // A long action's progress: a thin bar along the control's
                // bottom edge, so the control keeps its size and the screen
                // does not move.
                .overlay(alignment: .bottom) {
                    if isBusy, let fraction = actionPhase.progress {
                        ProgressView(value: fraction)
                            .progressViewStyle(.linear)
                            .controlSize(.mini)
                            .padding(.horizontal, 6)
                            .accessibilityLabel(Text("Progress"))
                    }
                }
            if actionPhase.phase == .error, let text = actionPhase.message {
                Label(text, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityAddTraits(.isStaticText)
            }
        }
    }
}

/// The control's accessibility label, with ", busy" while busy. A label
/// change keeps the control's identity, unlike adding a modifier only
/// while busy.
private struct APSKBusyName: ViewModifier {
    let name: String?
    let isBusy: Bool

    func body(content: Content) -> some View {
        if let name, !name.isEmpty {
            content.accessibilityLabel(Text(isBusy ? "\(name), busy" : name))
        } else {
            content
        }
    }
}

// MARK: - C entry points

private func apskActionCarrier(_ stateHandle: UnsafeMutableRawPointer) -> APSKActionPhaseCarrier? {
    Unmanaged<AnyObject>.fromOpaque(stateHandle).takeUnretainedValue() as? APSKActionPhaseCarrier
}

private func apskOnMain(_ block: @escaping () -> Void) {
    if Thread.isMainThread {
        block()
    } else {
        DispatchQueue.main.async(execute: block)
    }
}

/// Turns the contract on for the control behind `stateHandle` (Crystal
/// calls it when the control has an `action:`). Returns 1 when the state
/// carries an action phase, 0 otherwise.
@_cdecl("apsk_action_enable")
public func apskActionEnable(_ stateHandle: UnsafeMutableRawPointer) -> Int32 {
    guard let carrier = apskActionCarrier(stateHandle) else { return 0 }
    apskOnMain { carrier.actionPhase.runsActions = true }
    return 1
}

/// Ends the running action with Crystal's outcome (`kind` is an
/// `APSKActionOutcomeKind` raw value; `message` may be NULL).
@_cdecl("apsk_action_finish")
public func apskActionFinish(
    _ stateHandle: UnsafeMutableRawPointer,
    _ kind: Int32,
    _ cMessage: UnsafePointer<CChar>?
) {
    guard let carrier = apskActionCarrier(stateHandle) else { return }
    let outcome = APSKActionOutcomeKind(rawValue: kind) ?? .changed
    let text = cMessage.map { String(cString: $0) }
    apskOnMain { carrier.actionPhase.finish(outcome, message: text) }
}

/// The control's current phase (an `APSKActionPhaseKind` raw value), or -1
/// when the state carries none. Main thread only; used by specs and probes.
/// Puts the control behind `stateHandle` straight into busy: it was
/// rendered while its action runs. Callable from any thread.
@_cdecl("apsk_action_resume")
public func apskActionResume(_ stateHandle: UnsafeMutableRawPointer) {
    guard let carrier = apskActionCarrier(stateHandle) else { return }
    apskOnMain { carrier.actionPhase.resumeBusy() }
}

/// Shows how far a long action has got (0 to 1) as a bar along the
/// control's bottom edge while it is busy. Callable from any thread.
@_cdecl("apsk_action_progress")
public func apskActionProgress(_ stateHandle: UnsafeMutableRawPointer, _ fraction: Double) {
    guard let carrier = apskActionCarrier(stateHandle) else { return }
    apskOnMain { carrier.actionPhase.report(progress: fraction) }
}

@_cdecl("apsk_action_phase")
public func apskActionPhase(_ stateHandle: UnsafeMutableRawPointer) -> Int32 {
    guard let carrier = apskActionCarrier(stateHandle) else { return -1 }
    return carrier.actionPhase.phase.rawValue
}

/// Takes one more retain on a state object, so a control's state outlives a
/// rebuild while its action runs; balance it with `apsk_state_release`.
@_cdecl("apsk_state_retain")
public func apskStateRetain(_ stateHandle: UnsafeMutableRawPointer?) {
    guard let handle = stateHandle else { return }
    _ = Unmanaged<AnyObject>.fromOpaque(handle).retain()
}
