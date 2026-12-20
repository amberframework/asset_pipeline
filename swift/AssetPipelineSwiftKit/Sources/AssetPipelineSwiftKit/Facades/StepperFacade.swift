// StepperFacade — SwiftUI Stepper(value:in:step:) bridge.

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
        let step = overrides.step?.doubleValue ?? 1.0

        var content = AnyView(RollingStepper(storage: storage, label: label,
                                              range: minimum...maximum, step: step))

        if let name = overrides.labelIcon, let icon = APSKIconName(rawValue: name) {
            let stepper = content
            content = AnyView(HStack {
                APSKControlGlyph(icon)
                stepper
            })
        }
        content = CommonModifiers.apply(content, overrides: overrides)
        return HostingHelpers.host(DoubleHost(storage: storage, content: content))
    }
}

private struct RollingStepper: View {
    @ObservedObject var storage: DoubleStorage
    let label: String
    let range: ClosedRange<Double>
    let step: Double
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Stepper(value: storage.binding, in: range, step: step) {
            HStack {
                if !label.isEmpty { Text(label) }
                let number = Text(storage.value, format: .number).monospacedDigit()
                if #available(iOS 17.0, macOS 14.0, *), !reduced {
                    number.contentTransition(.numericText(value: storage.value))
                } else {
                    number.id(storage.value).transition(.opacity)
                }
            }
            .animation(reduced ? APSKDefaultMotion.fade : APSKDefaultMotion.fast, value: storage.value)
        }
    }
}
