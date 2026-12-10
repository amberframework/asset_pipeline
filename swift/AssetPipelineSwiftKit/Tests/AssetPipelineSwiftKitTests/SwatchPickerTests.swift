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

    private func host(selected: Int) -> (SwatchPickerHost, IntStorage) {
        let storage = IntStorage(initial: selected, token: 0)
        let host = SwatchPickerHost(storage: storage, appearance: .swatchRow,
                                    items: [.init(name: "Red", color: .red), .init(name: "Blue", color: .blue)],
                                    selectionRing: .labelColor)
        return (host, storage)
    }

    func testChoosingTheFirstAndLastSwatchWritesItsIndex() {
        let (picker, storage) = host(selected: 1)
        XCTAssertTrue(picker.choose(0))
        XCTAssertEqual(storage.value, 0)
        XCTAssertEqual(picker.selected?.name, "Red")
        XCTAssertTrue(picker.choose(1))
        XCTAssertEqual(storage.value, 1)
    }

    func testChoosingClosesTheOpenPaletteAndARefusedChoiceLeavesItOpen() {
        let (picker, _) = host(selected: 1)
        picker.palette.isPresented = true
        XCTAssertFalse(picker.choose(2))
        XCTAssertTrue(picker.palette.isPresented)
        XCTAssertTrue(picker.choose(0))
        XCTAssertFalse(picker.palette.isPresented)
    }

    func testChoosingOneStepOutsideThePaletteChangesNothing() {
        let (picker, storage) = host(selected: 1)
        XCTAssertFalse(picker.choose(-1))
        XCTAssertFalse(picker.choose(2))
        XCTAssertEqual(storage.value, 1)
    }

    func testASelectionOutsideThePaletteShowsNoSwatch() {
        XCTAssertNil(host(selected: 2).0.selected)
        XCTAssertNil(host(selected: -1).0.selected)
        XCTAssertEqual(host(selected: 0).0.selected?.name, "Red")
    }
}
#endif
