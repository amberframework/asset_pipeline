// SegmentedControlOverrides — per-SegmentedControl overrides above ViewOverrides.

import Foundation

@objc(APSKSegmentedControlOverrides)
public class SegmentedControlOverrides: ViewOverrides {
    @objc public var segmentIcons: [String] = []
    @objc public override init() { super.init() }
}
