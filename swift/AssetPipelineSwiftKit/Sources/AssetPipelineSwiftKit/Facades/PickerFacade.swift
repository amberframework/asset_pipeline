// PickerFacade — SwiftUI Picker(...) with configurable picker style.

import SwiftUI
import Foundation

@objc(APSKPickerFacade)
public class PickerFacade: NSObject {
    @objc public static func makePicker(
        label: String,
        options: [String],
        selectedIndex: Int,
        overrides: PickerOverrides,
        actionToken: UInt64
    ) -> APSKPlatformView {
        let storage = IntStorage(initial: selectedIndex, token: actionToken)

        #if os(macOS)
        if let appearance = overrides.swatchAppearance.flatMap(SwatchPickerHost.Appearance.init(rawValue:)) {
            let colors = overrides.swatchColors ?? []
            let items = options.enumerated().map { index, name in
                SwatchPickerHost.Item(name: name, color: index < colors.count ? colors[index] : .clear)
            }
            let swatches = SwatchPickerHost(storage: storage, appearance: appearance, items: items,
                                            selectionRing: overrides.swatchSelectionRingColor ?? .labelColor)
            return HostingHelpers.host(CommonModifiers.apply(AnyView(swatches), overrides: overrides))
        }
        #endif

        var content: AnyView = AnyView(
            Picker(label, selection: storage.binding) {
                ForEach(Array(options.enumerated()), id: \.offset) { idx, opt in
                    Text(opt).tag(idx)
                }
            }
        )

        switch overrides.pickerStyle {
        case "menu":
            content = AnyView(content.pickerStyle(.menu))
        case "wheel":
            #if canImport(UIKit)
            content = AnyView(content.pickerStyle(.wheel))
            #endif
        case "segmented":
            content = AnyView(content.pickerStyle(.segmented))
        case "inline":
            content = AnyView(content.pickerStyle(.inline))
        case "navigationlink":
            #if canImport(UIKit)
            content = AnyView(content.pickerStyle(.navigationLink))
            #endif
        default: break
        }

        content = CommonModifiers.apply(content, overrides: overrides)
        return HostingHelpers.host(IntHost(storage: storage, content: content))
    }
}
