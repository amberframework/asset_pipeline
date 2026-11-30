// StepperOverrides — per-Stepper overrides above ViewOverrides.

import Foundation

@objc(APSKStepperOverrides)
public class StepperOverrides: ViewOverrides {
    @objc public var step: NSNumber? = nil
    @objc public var wraps: NSNumber? = nil
    /// Which way the value's digits roll: an `APSKDigitRollDirection` raw
    /// value. nil = follow the button (plus rolls up, minus rolls down).
    @objc public var rollDirection: NSNumber? = nil

    @objc public override init() { super.init() }
}
