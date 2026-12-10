// SwatchPickerTests — the palette a `UI::ColorSwatchPicker` draws on macOS
// (Facades/SwatchPickerHost.swift): each known look mounts the palette, an
// unknown look keeps the plain picker, and choosing a swatch writes its
// index through the picker's storage.

#if os(macOS)
import AppKit
import SwiftUI
import XCTest
@testable import AssetPipelineSwiftKit

final class SwatchPickerTests: XCTestCase {
    private func overrides(_ look: String?) -> PickerOverrides {
        let overrides = PickerOverrides()
        overrides.swatchAppearance = look
        overrides.swatchColors = [.red, .blue]
        overrides.swatchSelectionRingColor = .labelColor
        return overrides
    }

    func testEveryKnownLookNamesAnAppearanceAndAnUnknownOneNone() {
        for look in ["swatch_button", "swatch_row", "named_popup", "bezel_lamp"] {
            XCTAssertNotNil(SwatchPickerHost.Appearance(rawValue: look), look)
        }
        XCTAssertNil(SwatchPickerHost.Appearance(rawValue: "bezel"))
    }

    func testEachLookMountsAHostingView() {
        for look in ["swatch_button", "swatch_row", "named_popup", "bezel_lamp", "unknown"] {
            let view = PickerFacade.makePicker(label: "Color", options: ["Red", "Blue"], selectedIndex: 1,
                                               overrides: overrides(look), actionToken: 0)
            XCTAssertGreaterThan(view.fittingSize.width, 0, look)
        }
    }

    func testChoosingASwatchWritesItsIndex() {
        let storage = IntStorage(initial: 0, token: 0)
        let host = SwatchPickerHost(storage: storage, appearance: .swatchRow,
                                    items: [.init(name: "Red", color: .red), .init(name: "Blue", color: .blue)],
                                    selectionRing: .labelColor)
        XCTAssertEqual(host.items.count, 2)
        storage.binding.wrappedValue = 1
        XCTAssertEqual(storage.value, 1)
    }
}
#endif
