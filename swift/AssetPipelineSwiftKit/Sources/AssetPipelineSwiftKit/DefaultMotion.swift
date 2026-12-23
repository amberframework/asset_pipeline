import SwiftUI
import QuartzCore

// Select the SwiftUI property wrapper by type. The macOS 27 Command
// Line Tools SDK also declares a State macro whose plugin ships with Xcode.
typealias APSKViewState<Value> = SwiftUI.State<Value>

// The Swift values are generated from the same scale as UI::Motion.
// An explicit animation, or a transaction that disables animations, wins.
enum APSKDefaultMotion {
    static let fast = AssetPipelineMotion.easeStandard.animation(duration: AssetPipelineMotion.durationFast)
    static let press = AssetPipelineMotion.easeOut.animation(duration: AssetPipelineMotion.durationInstant)
    static let fade = AssetPipelineMotion.easeStandard.animation(duration: AssetPipelineMotion.durationReducedMotion)

    static func replacement(reduced: Bool) -> CATransition {
        let transition = CATransition()
        transition.type = reduced ? .fade : .push
        if !reduced { transition.subtype = .fromRight }
        transition.timingFunction = AssetPipelineMotion.easeStandard.timingFunction
        transition.duration = reduced ? AssetPipelineMotion.durationReducedMotion : AssetPipelineMotion.durationBase
        return transition
    }
}

struct APSKDefaultTransaction: ViewModifier {
    @Environment(\.accessibilityReduceMotion) var reduced
    func body(content: Content) -> some View {
        content.transaction { transaction in
            if transaction.animation == nil && !transaction.disablesAnimations && !transaction.isContinuous {
                transaction.animation = reduced ? APSKDefaultMotion.fade : APSKDefaultMotion.fast
            }
        }
    }
}

struct APSKPressFeedback: ViewModifier {
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.isEnabled) var enabled
    @GestureState var held = false
    func body(content: Content) -> some View {
        content
            .opacity(enabled && held ? 0.82 : 1)
            .animation(reduced ? APSKDefaultMotion.fade : APSKDefaultMotion.press, value: held)
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .updating($held) { _, value, _ in value = true })
    }
}

struct APSKFocusFeedback: ViewModifier {
    @FocusState var focused: Bool
    func body(content: Content) -> some View {
        content.focused($focused).overlay {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(.tint, lineWidth: 2)
                .opacity(focused ? 1 : 0)
                .animation(APSKDefaultMotion.fast, value: focused)
                .allowsHitTesting(false)
        }
    }
}

struct APSKEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) var reduced
    @APSKViewState private var shown = false
    var slide = false
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(x: slide && !reduced && !shown ? 16 : 0)
            .onAppear {
                withAnimation(reduced ? APSKDefaultMotion.fade :
                              (slide ? AssetPipelineMotion.springSmooth.animation : APSKDefaultMotion.fast)) {
                    shown = true
                }
            }
            .onDisappear { shown = false }
    }
}

// Called just before UI::App swaps an already visible root. Keep the
// platform's interactive navigation stack and sheet gestures intact.
@MainActor @_cdecl("apsk_animate_replacement")
public func animateReplacement(_ pointer: UnsafeMutableRawPointer) {
    #if os(macOS)
    let view = Unmanaged<NSView>.fromOpaque(pointer).takeUnretainedValue()
    guard view.window?.isVisible == true else { return }
    let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    view.wantsLayer = true
    view.layer?.add(APSKDefaultMotion.replacement(reduced: reduced), forKey: kCATransition)
    #else
    let view = Unmanaged<UIView>.fromOpaque(pointer).takeUnretainedValue()
    guard view.window != nil else { return }
    view.layer.add(APSKDefaultMotion.replacement(reduced: UIAccessibility.isReduceMotionEnabled), forKey: kCATransition)
    #endif
}
