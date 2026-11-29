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
//   busy     still pending 100 ms after touch-up (this file's own timer):
//            a spinner replaces the label, which stays hidden underneath so
//            the control keeps its size, and the control is disabled.
//            Assistive technology hears "Busy".
//   success  Crystal reported `UI::ActionOutcome::Success`: a check mark
//            replaces the label for a moment, then the control is idle.
//   error    Crystal reported `UI::ActionOutcome::Failure`: the label comes
//            back, the message shows under the control and is announced,
//            and the control takes taps again.
//
// A control only enters these phases once Crystal has called
// `apsk_action_enable` on its state handle; controls wired with a plain
// `on_tap` keep firing on every tap and never pend.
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
    /// How long a control stays pending before it shows busy. SwiftUI
    /// commits the change in the next frame, so the busy look is on screen
    /// about 100 ms after touch-up (the lane gates it at 120 ms).
    public static let busyDelay: DispatchTimeInterval = .milliseconds(85)
    /// How long the success look holds before the control is idle again.
    public static let successHold: DispatchTimeInterval = .milliseconds(1000)

    @Published public private(set) var phase: APSKActionPhaseKind = .idle
    /// The error text under the control (error phase only).
    @Published public private(set) var message: String? = nil {
        didSet {
            guard (oldValue == nil) != (message == nil), let refit = sizeMayChange else { return }
            DispatchQueue.main.async(execute: refit)
        }
    }
    /// How far a long action has got (0 to 1), when it reports it; shown
    /// as a bar under the control while busy.
    @Published public private(set) var progress: Double? = nil

    /// Called (on the main thread, after SwiftUI has applied it) when the
    /// error message under the control appears or goes, so a control with
    /// a pinned size can take its new height (`apsk_action_pin_size`).
    var sizeMayChange: (() -> Void)?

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
        guard runsActions else { return true }
        if phase == .pending || phase == .busy { return false }
        generation += 1
        let armedFor = generation
        phase = .pending
        message = nil
        progress = nil
        arm(after: Self.busyDelay) { [weak self] in
            guard let self, self.generation == armedFor, self.phase == .pending else { return }
            self.phase = .busy
            APSKAnnounce.post("Busy")
        }
        return true
    }

    /// Applies Crystal's outcome. A finish with no action pending (the
    /// control was rebuilt, or Crystal answered twice) still lands: the
    /// outcome is what the person should see.
    public func finish(_ kind: APSKActionOutcomeKind, message newMessage: String?) {
        generation += 1
        phaseTimer?.cancel()
        phaseTimer = nil
        progress = nil
        switch kind {
        case .success:
            phase = .success
            message = nil
            let text = (newMessage?.isEmpty == false) ? newMessage! : "Done"
            APSKAnnounce.post(text)
            let armedFor = generation
            arm(after: Self.successHold) { [weak self] in
                guard let self, self.generation == armedFor, self.phase == .success else { return }
                self.phase = .idle
            }
        case .failure:
            phase = .error
            let text = (newMessage?.isEmpty == false) ? newMessage! : "Something went wrong"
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

/// Wraps a control's label so busy and success cover it in place: the
/// label keeps its layout at zero opacity, and the spinner or check mark
/// sits over it, so the control keeps its size. The control's
/// accessibility label is set explicitly (`apskActionPhase(_:name:)`),
/// since a zero-opacity label is not read.
struct APSKPhasedLabel<Content: View>: View {
    @ObservedObject var actionPhase: APSKActionPhaseState
    let content: Content

    init(_ actionPhase: APSKActionPhaseState, @ViewBuilder content: () -> Content) {
        self.actionPhase = actionPhase
        self.content = content()
    }

    var body: some View {
        let isCovered = actionPhase.phase == .busy || actionPhase.phase == .success
        content
            .opacity(isCovered ? 0 : 1)
            .overlay {
                if actionPhase.phase == .busy {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
                } else if actionPhase.phase == .success {
                    Image(systemName: "checkmark").fontWeight(.semibold).accessibilityHidden(true)
                }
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

#if canImport(AppKit) && !canImport(UIKit)
/// Pins an action control's hosting view to its fitting size. A SwiftUI
/// update inside an `NSHostingView` with sizing constraints makes AppKit
/// re-solve the whole window's constraints (25 to 30 ms on a 40-row
/// screen of hosting views), so the busy and outcome looks, which keep the
/// control's size, would each stall the main thread. Pinned, they touch
/// only the control's own layers. The error message under the control
/// changes its height: the pin is refitted then, one window layout.
enum APSKPinnedSize {
    private static var constraintsKey = 0

    static func pin(_ view: NSView, phase: APSKActionPhaseState) {
        guard let hosting = view as? NSHostingView<AnyView> else { return }
        let fitting = hosting.fittingSize
        hosting.sizingOptions = []
        let width = hosting.widthAnchor.constraint(equalToConstant: fitting.width)
        let height = hosting.heightAnchor.constraint(equalToConstant: fitting.height)
        NSLayoutConstraint.activate([width, height])
        phase.sizeMayChange = { [weak hosting] in
            guard let hosting else { return }
            NSLayoutConstraint.deactivate([width, height])
            hosting.sizingOptions = [.intrinsicContentSize]
            let refitted = hosting.fittingSize
            hosting.sizingOptions = []
            width.constant = refitted.width
            height.constant = refitted.height
            NSLayoutConstraint.activate([width, height])
        }
    }
}

/// Pins the action control's hosting view (`viewHandle`) to its fitting
/// size; see `APSKPinnedSize`. Main thread.
@_cdecl("apsk_action_pin_size")
public func apskActionPinSize(_ stateHandle: UnsafeMutableRawPointer, _ viewHandle: UnsafeMutableRawPointer) {
    guard let carrier = apskActionCarrier(stateHandle) else { return }
    let view = Unmanaged<NSView>.fromOpaque(viewHandle).takeUnretainedValue()
    // After SwiftUI has applied `runsActions` (a toggle gains its spinner
    // slot), so the pinned size is the action control's own.
    DispatchQueue.main.async { APSKPinnedSize.pin(view, phase: carrier.actionPhase) }
}
#endif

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
