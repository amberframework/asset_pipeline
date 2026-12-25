// SegmentedControlFacade — SwiftUI Picker(...).pickerStyle(.segmented) bridge.

import SwiftUI
import Foundation

@objc(APSKSegmentedControlFacade)
public class SegmentedControlFacade: NSObject {
    @objc public static func makeSegmentedControl(
        segments: [String],
        selectedIndex: Int,
        overrides: SegmentedControlOverrides,
        actionToken: UInt64
    ) -> APSKPlatformView {
        if !segments.isEmpty && overrides.segmentIcons.count == segments.count {
            let selection = IntStorage(initial: selectedIndex, token: actionToken)
            let choices = GlyphChoices(storage: selection, names: overrides.segmentIcons, labels: segments)
            return HostingHelpers.host(CommonModifiers.apply(AnyView(choices), overrides: overrides))
        }
        let storage = IntStorage(initial: selectedIndex, token: actionToken)

        var content: AnyView = AnyView(
            Picker("", selection: storage.binding) {
                ForEach(Array(segments.enumerated()), id: \.offset) { idx, seg in
                    Text(seg).tag(idx)
                }
            }
            .pickerStyle(.segmented)
        )

        content = CommonModifiers.apply(content, overrides: overrides)
        return HostingHelpers.host(IntHost(storage: storage, content: content))
    }
}
