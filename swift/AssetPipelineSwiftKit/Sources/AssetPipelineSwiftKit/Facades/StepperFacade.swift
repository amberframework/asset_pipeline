// StepperFacade — SwiftUI Stepper(value:in:step:) bridge.
//
// The stepper shows its value after its label. On iOS 17 and macOS 14 and
// later the value rolls digit by digit (`contentTransition(.numericText)`)
// on `spring-snappy`, down when it decreases and up when it increases: the
// SwiftUI form of the AppKit stepper's digit roll. Under Reduce Motion (or
// the effects' override) the value cross-fades over 100 ms instead. VoiceOver
// reads the label as the name and the number as the value. iOS uses this
// facade; macOS uses it only for a stepper whose overrides the AppKit
// stepper cannot draw.

import SwiftUI
import Foundation

@objc(APSKStepperFacade)
public class StepperFacade: NSObject {
    @objc public static func makeStepper(
        label: String,
        value: Double,
        minimum: Double,
        maximum: Double,
        overrides: StepperOverrides,
        actionToken: UInt64
    ) -> APSKPlatformView {
        let storage = DoubleStorage(initial: value, token: actionToken)
        let roll = StepperRollState()
        let step = overrides.step?.doubleValue ?? 1.0
        let direction = overrides.rollDirection.flatMap { APSKDigitRollDirection(rawValue: $0.int32Value) } ?? .followChange

        var content: AnyView = AnyView(
            StepperHost(storage: storage, roll: roll, label: label, range: minimum...maximum, step: step, direction: direction)
        )

        content = CommonModifiers.apply(content, overrides: overrides)
        return HostingHelpers.host(content)
    }
}

/// Which way the stepper's value rolls on its next change. It lives in a
/// reference-type object, as the other facades keep their state (see
/// `DoubleStorage.suppressNextFire`), so it needs no SwiftUI `@State`: on
/// the macOS 26 SDK `@State` expands through the SwiftUIMacros compiler
/// plugin, which the Command Line Tools do not ship.
private final class StepperRollState {
    /// True when the value rolls down.
    var countsDown = false
}

/// The stepper with its value, rolling on change where SwiftUI can.
private struct StepperHost: View {
    @ObservedObject var storage: DoubleStorage
    let roll: StepperRollState
    let label: String
    let range: ClosedRange<Double>
    let step: Double
    let direction: APSKDigitRollDirection
    @Environment(\.accessibilityReduceMotion) private var systemReducesMotion

    /// Reduce Motion (design guide section 1.6): the value cross-fades over
    /// 100 ms instead of rolling. The effects' override (captures, specs)
    /// wins over the system setting.
    private var reducesMotion: Bool {
        APSKEffectEnvironment.reduceMotionOverride ?? systemReducesMotion
    }

    private var decimals: Int {
        var places = 0
        var scaled = step
        while places < 3, abs(scaled.rounded() - scaled) > 1e-9 {
            places += 1
            scaled *= 10
        }
        return places
    }

    private var valueText: String {
        decimals == 0 ? String(Int(storage.value.rounded())) : String(format: "%.\(decimals)f", storage.value)
    }

    var body: some View {
        Stepper(value: rollingBinding, in: range, step: step) {
            HStack(spacing: 8) {
                if !label.isEmpty { Text(label) }
                // The number is the value (below), not part of the name.
                rollingValue.accessibilityHidden(true)
            }
        }
        // VoiceOver reads the label as the name and the number as the value.
        .accessibilityValue(valueText)
    }

    /// The value binding, which picks the roll direction before the value
    /// changes, so the transition of this change already rolls the right way.
    /// Setting the value publishes `storage`, which draws the body again with
    /// the new direction.
    private var rollingBinding: Binding<Double> {
        Binding(
            get: { storage.value },
            set: { newValue in
                roll.countsDown = !direction.rollsUpward(changeGoesUp: newValue >= storage.value)
                storage.binding.wrappedValue = newValue
            }
        )
    }

    @ViewBuilder
    private var rollingValue: some View {
        if #available(iOS 17.0, macOS 14.0, *) {
            if reducesMotion {
                Text(valueText)
                    .monospacedDigit()
                    .contentTransition(.opacity)
                    .animation(.linear(duration: APSKEffectEnvironment.reducedMotionCrossFadeDuration), value: storage.value)
            } else {
                Text(valueText)
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: roll.countsDown))
                    .animation(AssetPipelineMotion.springSnappy.animation, value: storage.value)
            }
        } else {
            Text(valueText).monospacedDigit()
        }
    }
}
