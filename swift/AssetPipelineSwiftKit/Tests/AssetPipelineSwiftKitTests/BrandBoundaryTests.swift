import XCTest
@testable import AssetPipelineSwiftKit
#if os(macOS)
import AppKit
import SwiftUI
#else
import UIKit
#endif

@MainActor final class BrandBoundaryTests: XCTestCase {
    private func options(_ kind: String, _ fields: String = "") throws -> ComponentOptions {
        let message = """
        {"kind":"\(kind)","role":"Automatic","flexible":false,"fill":false\(fields)}
        """
        return try JSONDecoder().decode(ComponentOptions.self, from: Data(message.utf8))
    }

    private func text(_ label: NativeLabel) throws -> NSAttributedString {
        #if os(macOS)
        return label.attributedStringValue
        #else
        return try XCTUnwrap(label.attributedText)
        #endif
    }

    private func assertStyled(_ label: NativeLabel, _ value: String, _ original: NSAttributedString) throws {
        let actual = try text(label)
        XCTAssertEqual(actual.string, value)
        let style = original.attributes(at: 0, effectiveRange: nil)
        XCTAssertNotNil(style[.font])
        XCTAssertNotNil(style[.foregroundColor])
        XCTAssertEqual(actual, NSAttributedString(string: value, attributes: style))
    }

    func testEditorPermissionsAndSecureEntry() throws {
        let locked = try options("TextField", #","secure":true,"disabled":true,"text":"secret""#)
        let field = BrandEditor(locked, 0)
        let area = BrandEditor(try options("TextArea", #","editable":false"#), 0)
        #if os(macOS)
        let input = try XCTUnwrap(field.editor as? NSSecureTextField)
        let notes = try XCTUnwrap(area.editor as? NSTextView)
        #else
        let input = try XCTUnwrap(field.editor as? UITextField)
        XCTAssertTrue(input.isSecureTextEntry)
        let notes = try XCTUnwrap(area.editor as? UITextView)
        #endif
        XCTAssertFalse(input.isEnabled)
        XCTAssertFalse(notes.isEditable)
        for enabled in [true, false] {
            let next = try options("TextField", ",\"secure\":true,\"disabled\":\(!enabled)")
            XCTAssertTrue(locked.accepts(next))
            XCTAssertTrue(field.applyBrandUpdate(next))
            XCTAssertTrue(area.applyBrandUpdate(try options("TextArea", ",\"editable\":\(enabled)")))
            XCTAssertEqual(input.isEnabled, enabled)
            XCTAssertEqual(notes.isEditable, enabled)
        }
        let plain = try options("TextField", #","secure":false,"disabled":true"#)
        XCTAssertFalse(locked.accepts(plain))
        XCTAssertFalse(plain.accepts(locked))
        #if os(macOS)
        XCTAssertFalse(BrandEditor(plain, 0).editor is NSSecureTextField)
        #else
        XCTAssertFalse(try XCTUnwrap(BrandEditor(plain, 0).editor as? UITextField).isSecureTextEntry)
        #endif
    }

    func testImageRasterizationAtBothDimensionLimitsAndCacheReuse() throws {
        XCTAssertNil(ComponentStyle.load("missing-pet-image"))
        #if os(macOS)
        for side in [0, 1, 256, 257] {
            for size in [CGSize(width: side, height: 1), CGSize(width: 1, height: side)] {
                let name = "test-\(size.width)-\(size.height)"
                let image = NSImage(size: size)
                let result = ComponentStyle.load(image, named: name)
                let accepted = (1...256).contains(side)
                XCTAssertEqual(result !== image, accepted)
                XCTAssertEqual(ComponentStyle.load(name) === result, accepted)
            }
        }
        #endif
    }

    private func theme(durations: [String: Double]? = nil) -> NativeTheme {
        let paint = NativeTheme.Paint(r: 0, g: 0, b: 0, a: 1)
        let palette = NativeTheme.Palette(canvas: paint, panel: paint, raised: paint, field: paint,
            ink: paint, secondary: paint, muted: paint, inverse: paint, link: paint, line: paint,
            border: paint, error: paint, focus: nil, primary: nil, pressed: nil, selection: nil)
        let shadow = NativeTheme.Shadow(x: 0, y: 1, blur: 2, color: paint)
        return NativeTheme(light: palette, dark: palette, componentPalette: ["test": ["000000","ffffff"]],
            durations: durations, steps: [2, 4, 8], interfaceFace: "", displayFace: "", bodySize: 14, displaySize: 24,
            fieldRadius: 10, cardRadius: 14, surfaceRadius: 16, inset: 16, gap: 8, padding: 12,
            raised: [shadow], floating: [shadow, shadow], overlay: [shadow, shadow, shadow])
    }

    #if os(macOS)
    func testThemedCardPaintsOneRoundedFillAndOrdinaryBackgroundStaysSquare() throws {
        let old = NativeTheme.current
        defer { NativeTheme.current = old }
        NativeTheme.current = theme()
        let overrides = CardOverrides()
        overrides.backgroundColor = NSColor.red.withAlphaComponent(0.5)
        overrides.elevation = 0
        let card = try XCTUnwrap(CardFacade.makeCard(childViews: [], overrides: overrides) as? NSHostingView<AnyView>)
        let plain = CommonModifiers.apply(Color.clear.frame(width: 32, height: 32), overrides: overrides)
        for (view, corner) in [(card.rootView, 0.0), (plain, 0.5)] {
            let image = try XCTUnwrap(ImageRenderer(content: view).cgImage)
            let pixels = NSBitmapImageRep(cgImage: image)
            let center = try XCTUnwrap(pixels.colorAt(x: image.width / 2, y: image.height / 2)?.usingColorSpace(.sRGB))
            XCTAssertEqual(center.redComponent, 1, accuracy: 0.01)
            XCTAssertEqual(center.alphaComponent, 0.5, accuracy: 0.01)
            let edge = try XCTUnwrap(pixels.colorAt(x: 0, y: 0))
            XCTAssertEqual(edge.alphaComponent, CGFloat(corner), accuracy: 0.01)
        }
    }
    #endif

    func testThemeUsesTheDefaultSizeForInvalidOverrides() {
        let current = theme()
        for size in [CGFloat.zero, -1, .nan, .infinity] {
            XCTAssertEqual(current.font(size: size), current.font())
        }
        XCTAssertNotEqual(current.font(size: 1), current.font())
    }

    func testErrorRingSurvivesBlurAndOrdinaryFocusClears() throws {
        for invalid in [false, true] {
            let field = BrandEditor(try options("TextField", invalid ? #","error":"Required""# : ""), 0)
            XCTAssertEqual(field.border.focusActive, invalid)
            field.focus(true)
            XCTAssertTrue(field.border.focusActive)
            field.focus(false)
            XCTAssertEqual(field.border.focusActive, invalid)
        }
    }

    func testShadowsRejectNonfiniteAndNonpositiveLevels() {
        let theme = theme()
        for level in [-Double.infinity, -1, 0, .infinity, .nan] {
            XCTAssertTrue(theme.shadows(level).isEmpty, "Unexpected elevation for \(level)")
        }
        for (level, count) in [(0.5, 1), (1, 1), (1.5, 2), (2, 2), (2.5, 3), (3, 3)] {
            XCTAssertEqual(theme.shadows(level).count, count)
        }
    }

    func testSpacingUsesOnlyPopulatedSteps() {
        let old = NativeTheme.current
        defer { NativeTheme.current = old }
        NativeTheme.current = nil
        XCTAssertEqual(ComponentStyle.space(0), 0)
        NativeTheme.current = theme()
        XCTAssertEqual(ComponentStyle.space(0), 2)
        XCTAssertEqual(ComponentStyle.space(2), 8)
        XCTAssertEqual(ComponentStyle.space(3), 0)
        XCTAssertEqual(ComponentStyle.space(.max), 0)
    }

    func testIconOnlyPatchRestoresSymbolWhenNameAndTextAreMissing() throws {
        var spec = try options("IconButton", #","icon":"add""#)
        let button = BrandButton.make(spec, token: 0)
        func label() -> String? {
            #if os(macOS)
            return button.accessibilityLabel()
            #else
            return button.accessibilityLabel
            #endif
        }
        XCTAssertEqual(label(), "add")
        spec.name = "Add pet"
        XCTAssertTrue(button.applyBrandUpdate(spec))
        XCTAssertEqual(label(), "Add pet")
        spec.name = nil
        XCTAssertTrue(button.applyBrandUpdate(spec))
        XCTAssertEqual(label(), "add")
    }

    func testLabelOnlySegmentPatchPreservesSelection() throws {
        var spec = try options("SegmentedControl", #","labels":["A","B"],"index":1"#)
        let control = BrandLayout.segments(spec, 0)
        let last = try XCTUnwrap(control.findComponent("segment:1") as? BrandButton)
        XCTAssertTrue(last.chosen)
        XCTAssertEqual(last.caption, "B")
        spec.labels = ["C", "D"]
        XCTAssertTrue(control.applyBrandUpdate(spec, checking: true))
        XCTAssertEqual(last.caption, "B")
        XCTAssertTrue(last.chosen)
        spec.index = nil
        XCTAssertTrue(control.applyBrandUpdate(spec))
        XCTAssertEqual(last.caption, "D")
        XCTAssertTrue(last.chosen)
        spec.index = 0
        XCTAssertTrue(control.applyBrandUpdate(spec))
        XCTAssertFalse(last.chosen)
    }

    func testStepperRefusesMissingValueAndAcceptsTheNextUpdate() throws {
        var spec = try options("Stepper", #","minimum":1,"maximum":2,"value":1"#)
        let control = BrandLayout.stepper(spec, 0)
        let plus = try XCTUnwrap(control.findComponent("increase") as? BrandButton)
        XCTAssertTrue(plus.isEnabled)
        spec.value = nil
        XCTAssertFalse(control.applyBrandUpdate(spec))
        XCTAssertTrue(plus.isEnabled)
        spec.value = 2
        XCTAssertTrue(control.applyBrandUpdate(spec))
        XCTAssertFalse(plus.isEnabled)
    }

    func testSubmissionOrdersBothOutcomesWithNonpositiveOrMissingHolds() async {
        let old = NativeTheme.current
        defer { NativeTheme.current = old }
        for current in [theme(durations: ["press": 0.02, "busy": -1]), theme(durations: ["busy": 0]), nil] {
            NativeTheme.current = current
            for ok in [true, false] {
                let button = BrandButton("Save") {}
                let finished = expectation(description: "phase reset")
                var phases = [button.phase]
                button.submit({
                    phases.append(button.phase)
                    DispatchQueue.main.async { phases.append(button.phase) }
                    return ok
                }) {
                    phases.append(button.phase)
                    finished.fulfill()
                }
                phases.append(button.phase)
                await fulfillment(of: [finished], timeout: 2)
                XCTAssertEqual(phases, ["", "press", "busy", ok ? "success" : "error", ""])
                XCTAssertEqual(button.phase, "")
            }
        }
    }

    func testCacheLimitsAndReuseAfterEviction() {
        func check<Value: AnyObject>(_ cache: NSCache<NSString, Value>, _ object: Value, limit: UInt8) {
            defer { cache.removeAllObjects() }
            cache.removeAllObjects()
            XCTAssertEqual(cache.countLimit, Int(limit))
            let keys = (0...Int(limit)).map { "entry-\($0)" as NSString }
            func retained() -> Int { keys.filter { cache.object(forKey: $0) != nil }.count }
            XCTAssertEqual(retained(), 0)
            for key in keys.dropLast() { cache.setObject(object, forKey: key) }
            XCTAssertEqual(retained(), Int(limit))
            cache.setObject(object, forKey: keys[Int(limit)])
            // NSCache limits are advisory. Force a known eviction after
            // crossing the limit, then verify that the slot can be refilled.
            cache.removeObject(forKey: keys[0])
            XCTAssertNil(cache.object(forKey: keys[0]))
            cache.setObject(object, forKey: keys[0])
            XCTAssertTrue(cache.object(forKey: keys[0]) === object)
            cache.removeAllObjects()
            XCTAssertEqual(retained(), 0)
        }
        let font = ComponentStyle.font(weight: .max)
        XCTAssertEqual(font.pointSize, ComponentStyle.font(weight: 0).pointSize)
        XCTAssertNil(UInt16(exactly: 65_536))
        XCTAssertNil(UInt8(exactly: 256))
        check(ComponentStyle.colors, ControlColor.clear, limit: 96)
        check(ComponentStyle.fonts, font, limit: 128)
        check(ComponentStyle.faces, CTFontCopyFontDescriptor(font), limit: 12)
        let images = ComponentStyle.images
        XCTAssertEqual(images.totalCostLimit, 16 * 1024 * 1024)
        let image = ControlImage()
        check(images, image, limit: 32)
        images.setObject(image, forKey: "full", cost: images.totalCostLimit)
        XCTAssertNotNil(images.object(forKey: "full"))
        images.setObject(image, forKey: "extra", cost: 1)
        images.removeObject(forKey: "full")
        XCTAssertNil(images.object(forKey: "full"))
        images.setObject(image, forKey: "extra", cost: 1)
        XCTAssertTrue(images.object(forKey: "extra") === image)
        images.removeAllObjects()
    }

    func testThemeInstallFlushesBoundedCachesAndReplacesCanvas() {
        let old = NativeTheme.current
        defer { NativeTheme.current = old }
        XCTAssertEqual(ComponentStyle.fonts.countLimit, 128)
        XCTAssertEqual(ComponentStyle.colors.countLimit, 96)
        XCTAssertEqual(ComponentStyle.faces.countLimit, 12)
        NativeTheme.current = theme()
        let root = BrandSurface()
        let content = BrandSurface()
        root.addSubview(content)
        for _ in 0..<3 { applyCanvas(Unmanaged.passUnretained(root).toOpaque()) }
        #if os(macOS)
        XCTAssertEqual(root.subviews.count, 2)
        XCTAssertTrue(root.subviews.last === content)
        #endif
        let font = ComponentStyle.font()
        let face = CTFontCopyFontDescriptor(font)
        ComponentStyle.fonts.setObject(font, forKey: "test")
        ComponentStyle.faces.setObject(face, forKey: "test")
        _ = ComponentStyle.adaptiveColor("test")
        XCTAssertNotNil(ComponentStyle.colors.object(forKey: "test"))
        XCTAssertNotNil(ComponentStyle.fonts.object(forKey: "test"))
        XCTAssertNotNil(ComponentStyle.faces.object(forKey: "test"))
        XCTAssertTrue(installNativeTheme(nil))
        XCTAssertNil(ComponentStyle.colors.object(forKey: "test"))
        XCTAssertNil(ComponentStyle.fonts.object(forKey: "test"))
        XCTAssertNil(ComponentStyle.faces.object(forKey: "test"))
    }

    func testSelectionRejectsMissingOrOutOfBoundsIndexesAndShortIconLists() throws {
        let storage = IntStorage(initial: 1, token: 0)
        let swap = APSKTabSwap()
        let binding = swap.binding(storage, count: 3)
        for (index, expected) in [(-1, 1), (0, 0), (2, 2), (3, 2)] {
            binding.wrappedValue = index
            XCTAssertEqual(storage.value, expected)
        }
        swap.binding(storage, count: 0).wrappedValue = 0
        XCTAssertEqual(storage.value, 2)
        let spec = try options("TabView", #","labels":["One","Two"],"icons":["add"]"#)
        let tabs = BrandLayout.tabs(spec, BrandSurface(), token: 0)
        XCTAssertEqual((tabs.findComponent("tab:0") as? BrandButton)?.symbol, "add")
        XCTAssertEqual((tabs.findComponent("tab:1") as? BrandButton)?.symbol, "")
    }

    func testUnsignedOptionBoundariesAndExactRefusals() throws {
        let missing = try options("Grid")
        XCTAssertNil(missing.limit)
        XCTAssertNil(missing.gap)
        XCTAssertNil(missing.columns)
        XCTAssertNil(missing.index)
        for (field, type, maximum) in [("limit", "UInt16", 65535), ("gap", "UInt8", 255),
                                       ("columns", "UInt8", 255), ("index", "UInt16", 65535)] {
            for value in [-1, maximum + 1] {
                XCTAssertThrowsError(try options("Grid", ",\"\(field)\":\(value)")) { error in
                    switch error {
                    case DecodingError.dataCorrupted(let context):
                        XCTAssertEqual(context.codingPath.map(\.stringValue), [field])
                        XCTAssertEqual(context.debugDescription, "Expected \(type) in 0...\(maximum).")
                    default:
                        XCTFail("Unexpected error for \(field): \(error)")
                    }
                }
            }
        }
        let zero = try options("Grid", #","limit":0,"gap":0,"columns":0,"index":0"#)
        XCTAssertEqual(zero.limit, 0)
        XCTAssertEqual(zero.gap, 0)
        XCTAssertEqual(zero.columns, 0)
        XCTAssertEqual(zero.index, 0)
        let last = try options("Grid", #","limit":65535,"gap":255,"columns":255,"index":65535"#)
        XCTAssertEqual(last.limit, 65535)
        XCTAssertEqual(last.gap, 255)
        XCTAssertEqual(last.columns, 255)
        XCTAssertEqual(last.index, 65535)
        XCTAssertEqual(ComponentStyle.space(255), 0)
    }

    func testEditorLimitsAndSingleLineWriteback() throws {
        for limit in [nil, 0, 1, 65535] as [Int?] {
            let field = BrandEditor(try options("TextField", limit.map { ",\"limit\":\($0)" } ?? ""), 0)
            let expected = String(repeating: "é", count: limit ?? 2)
            let extra = expected + "🐈"
            #if os(macOS)
            let input = try XCTUnwrap(field.editor as? NSTextField)
            input.stringValue = extra
            field.updated(extra)
            XCTAssertEqual(input.stringValue, limit == nil ? extra : expected)
            #else
            let input = try XCTUnwrap(field.editor as? UITextField)
            input.text = extra
            field.updated(extra)
            XCTAssertEqual(input.text, limit == nil ? extra : expected)
            #endif
        }
    }

    func testAreaCounterKeepsAttributesOnNativeAndPatchedEdits() throws {
        var spec = try options("TextArea", #","limit":2,"message":"Notes""#)
        let field = BrandEditor(spec, 0)
        let label = try XCTUnwrap(field.countLabel)
        let original = try text(label)
        XCTAssertEqual(original.string, "0 / 2")
        field.updated("abc")
        try assertStyled(label, "2 / 2", original)
        #if os(macOS)
        XCTAssertEqual((field.editor as? NSTextView)?.string, "ab")
        #else
        XCTAssertEqual((field.editor as? UITextView)?.text, "ab")
        #endif
        spec.text = "a"
        XCTAssertTrue(field.applyBrandUpdate(spec))
        try assertStyled(label, "1 / 2", original)
    }

    func testStepperRejectsInvalidRangesAndClampsBothWaysWithoutLosingAttributes() throws {
        for fields in [#","step":0"#, #","step":-1"#, #","minimum":2,"maximum":1"#] {
            let invalid = BrandLayout.stepper(try options("Stepper", fields), 0)
            XCTAssertNil(invalid.findComponent("increase"))
        }
        var spec = try options("Stepper", #","step":0.1,"minimum":0,"maximum":0.3,"value":-1"#)
        let control = BrandLayout.stepper(spec, 0)
        let label = try XCTUnwrap(control.findComponent("stepperValue") as? NativeLabel)
        let plus = try XCTUnwrap(control.findComponent("increase") as? BrandButton)
        let minus = try XCTUnwrap(control.findComponent("decrease") as? BrandButton)
        let original = try text(label)
        XCTAssertEqual(original.string, "0")
        XCTAssertFalse(minus.isEnabled)
        for value in ["0.1", "0.2", "0.3", "0.3"] {
            plus.fire()
            try assertStyled(label, value, original)
        }
        XCTAssertFalse(plus.isEnabled)
        minus.fire()
        try assertStyled(label, "0.2", original)
        for (value, expected) in [(0.11, "0.1"), (1, "0.3"), (-1, "0")] {
            spec.value = value
            XCTAssertTrue(control.applyBrandUpdate(spec))
            try assertStyled(label, expected, original)
        }
        XCTAssertFalse(minus.isEnabled)
        XCTAssertTrue(plus.isEnabled)
    }

    func testSliderClampsAtCreationAndOnPatch() throws {
        for (value, expected) in [(0, 1), (1, 1), (12, 12), (13, 12)] {
            var spec = try options("Slider", ",\"minimum\":1,\"maximum\":12,\"value\":\(value)")
            let slider = BrandSlider(spec, 0)
            XCTAssertEqual(slider.current, Double(expected))
            spec.value = nil
            XCTAssertFalse(slider.applyBrandUpdate(spec))
            spec.value = CGFloat(13 - value)
            XCTAssertTrue(slider.applyBrandUpdate(spec))
            XCTAssertEqual(slider.current, Double(13 - expected))
        }
    }

    func testPatchPreservesAnUnspecifiedToggleAndSynchronizesButtonShadow() throws {
        let toggle = BrandSwitch(active: true)
        XCTAssertTrue(toggle.applyBrandUpdate(try options("Toggle")))
        XCTAssertTrue(toggle.active)
        XCTAssertTrue(toggle.applyBrandUpdate(try options("Toggle", #","checked":false"#)))
        XCTAssertFalse(toggle.active)
        let button = BrandButton("Save") {}
        for fields in [#","style":"Prominent""#, #","destructive":true"#] {
            XCTAssertEqual(button.componentLayer.shadowOpacity, 0)
            XCTAssertTrue(button.applyBrandUpdate(try options("Button", fields)))
            XCTAssertGreaterThan(button.componentLayer.shadowOpacity, 0)
            XCTAssertTrue(button.applyBrandUpdate(try options("Button")))
            XCTAssertEqual(button.componentLayer.shadowOpacity, 0)
        }
        XCTAssertFalse(toggle.applyBrandUpdate(try options("Button")))
    }

    func testGridColumnLimitsAndBoundedSlots() throws {
        for (count, width) in [(0, 1), (1, 1), (2, 2), (16, 16), (17, 16), (255, 16)] as [(UInt8, Int)] {
            let cell = BrandSurface()
            let grid = BrandLayout.grid([cell], columns: count, horizontal: 1, vertical: 2)
            if width == 1 {
                let stack = try XCTUnwrap(grid as? NativeStack)
                XCTAssertEqual(stack.arrangedSubviews, [cell])
            } else {
                let row = try XCTUnwrap(grid as? BrandGridRow)
                XCTAssertEqual(row.firstControl(NativeStack.self)?.arrangedSubviews.count, width)
                let json = """
                {"kind":"Grid","role":"Automatic","columns":\(count),"fill":false,"flexible":false}
                """
                XCTAssertTrue(arrange(row, [cell], json))
                XCTAssertFalse(arrange(row, [], #"{"kind":"Grid","role":"Automatic","columns":0,"fill":false,"flexible":false}"#))
                XCTAssertTrue(cell.superview === row)
                XCTAssertTrue(row.arrange((0..<width).map { _ in BrandSurface() }))
                XCTAssertNil(cell.superview)
                XCTAssertFalse(row.arrange((0...width).map { _ in BrandSurface() }))
            }
            let rows = BrandLayout.gridRows([BrandSurface()], columns: count, horizontal: 1)
            XCTAssertEqual(rows.count, 1)
            XCTAssertEqual((rows.first as? NativeStack)?.arrangedSubviews.count, width)
        }
    }

    func testGridWrapsAndRearrangesFiveCellsIntoThreeRows() throws {
        let cells = (0..<5).map { _ in BrandSurface() }
        let root = BrandLayout.grid(cells, columns: 2, horizontal: 1, vertical: 2)
        let stack = try XCTUnwrap(root as? NativeStack)
        func checkRows(_ expected: [BrandSurface], width: Int) throws {
            let rows = stack.arrangedSubviews
            XCTAssertEqual(rows.count, (expected.count + width - 1) / width)
            if width == 1 {
                XCTAssertEqual(rows, expected)
                return
            }
            var slots = [APSKPlatformView]()
            for view in rows {
                let row = try XCTUnwrap(view as? NativeStack)
                XCTAssertEqual(row.arrangedSubviews.count, width)
                slots += row.arrangedSubviews
            }
            XCTAssertEqual(Array(slots.prefix(expected.count)), expected)
        }
        try checkRows(cells, width: 2)
        let reversed = Array(cells.reversed())
        for (columns, width) in [(2, 2), (17, 16), (255, 16), (0, 1), (1, 1)] {
            let json = """
            {"kind":"Grid","role":"Automatic","columns":\(columns),"fill":false,"flexible":false}
            """
            XCTAssertTrue(arrange(root, reversed, json))
            try checkRows(reversed, width: width)
        }
        XCTAssertTrue(arrange(root, cells, #"{"kind":"Grid","role":"Automatic","fill":false,"flexible":false}"#))
        try checkRows(cells, width: 1)
    }

    func testGridReordersAnchorsAndReattachesAnExternallyRemovedCell() throws {
        let first = BrandSurface(), last = BrandSurface()
        let row = BrandGridRow(cells: [first, last], columns: 2, gap: 1)
        let slots = try XCTUnwrap(row.firstControl(NativeStack.self)).arrangedSubviews
        func checkSlot(_ cell: BrandSurface, _ index: Int) {
            XCTAssertTrue(cell.superview === row)
            let leading = row.constraints.filter { $0.firstItem === cell && $0.firstAttribute == .leading }
            XCTAssertEqual(leading.count, 1)
            XCTAssertTrue(leading.first?.secondItem === slots[index])
        }
        checkSlot(first, 0)
        checkSlot(last, 1)
        XCTAssertTrue(row.arrange([last, first]))
        checkSlot(last, 0)
        checkSlot(first, 1)
        first.removeFromSuperview()
        XCTAssertNil(first.superview)
        XCTAssertTrue(row.arrange([last]))
        checkSlot(last, 0)
        XCTAssertTrue(row.arrange([last, first]))
        checkSlot(first, 1)
        last.removeFromSuperview()
        XCTAssertTrue(row.arrange([last, first]))
        checkSlot(last, 0)
    }

    private func arrange(_ root: APSKPlatformView, _ children: [APSKPlatformView], _ json: String) -> Bool {
        let handles = children.map { Optional(Unmanaged.passUnretained($0).toOpaque()) }
        return handles.withUnsafeBufferPointer {
            apsk_brand_arrange(Unmanaged.passUnretained(root).toOpaque(), json, $0.baseAddress, UInt32($0.count))
        }
    }

    func testRepeatedGridArrangementPreservesIdentityAndReleasesDetachedCells() throws {
        let a = BrandSurface(), b = BrandSurface()
        let root = BrandLayout.grid([a, b], columns: 1, horizontal: 0, vertical: 0)
        let stack = try XCTUnwrap(root as? NativeStack)
        let json = #"{"kind":"Grid","role":"Automatic","columns":1,"fill":false,"flexible":false}"#
        for children in [[b, a], [a, b], [b], []] {
            XCTAssertTrue(arrange(root, children, json))
            XCTAssertEqual(stack.arrangedSubviews, children)
            for child in children {
                XCTAssertEqual(stack.constraints.filter { $0.firstItem === child && $0.secondItem === stack && $0.firstAttribute == .width }.count, 1)
            }
        }
        XCTAssertNil(a.superview)
        XCTAssertNil(b.superview)
        XCTAssertFalse(arrange(root, [], "{}"))
    }

    func testRearrangementReappliesNavigationSidebarAndSpacerRules() throws {
        for role in ["Navigation", "Sidebar", "Automatic"] {
            let kind = role == "Sidebar" ? "VStack" : "HStack"
            let json = """
            {"kind":"\(kind)","role":"\(role)","fill":false,"flexible":false,"spacing":9}
            """
            let spec = try JSONDecoder().decode(ComponentOptions.self, from: Data(json.utf8))
            let label = BrandTypography.label("Title")
            let space = BrandSurface(), flex = BrandSurface()
            space.componentID = "Spacer"
            flex.componentID = "flex"
            var children = [label, space, BrandSurface(), flex, BrandSurface()]
            let root = BrandLayout.group(spec, children)
            let stack = try XCTUnwrap(root.firstControl(NativeStack.self))
            for _ in 0..<3 {
                children.swapAt(0, 2)
                XCTAssertTrue(arrange(root, children, json))
                XCTAssertEqual(stack.arrangedSubviews, children)
                for spring in [space, flex] {
                    XCTAssertEqual(spring.constraints.filter { $0.priority.rawValue == 10 }.count, 1)
                }
                if role == "Navigation" {
                    XCTAssertTrue(root.constraints.contains { $0.firstItem === children[2] && $0.firstAttribute == .centerX })
                    XCTAssertTrue(stack.constraints.contains { $0.firstItem === children[4] && $0.secondItem === children[0] })
                }
                if role == "Sidebar" {
                    XCTAssertEqual(stack.customSpacing(after: children[0]), ComponentStyle.inset)
                    XCTAssertEqual(stack.customSpacing(after: children[2]), 9)
                } else {
                    XCTAssertEqual(label.constraints.filter { $0.priority.rawValue == 695 }.count, 1)
                }
            }
        }
    }

    func testPressRejectsReentryAndRemovalInvalidatesPendingPhases() async {
        let parent = BrandSurface()
        let button = BrandButton("Save") {}
        parent.addSubview(button)
        var events = [String]()
        button.submit({ events.append("stale"); return true }) { events.append("stale completion") }
        XCTAssertEqual(button.phase, "press")
        button.submit({ events.append("reentry"); return true }) { events.append("reentry completion") }
        button.removeFromSuperview()
        XCTAssertEqual(button.phase, "")
        parent.addSubview(button)
        let finished = expectation(description: "new submission")
        button.submit({
            events.append(button.phase)
            return true
        }) {
            events.append(button.phase)
            finished.fulfill()
        }
        button.submit({ events.append("duplicate"); return false }) { events.append("duplicate completion") }
        await fulfillment(of: [finished], timeout: 3)
        XCTAssertEqual(events, ["busy", ""])
        XCTAssertFalse(button.componentLayer.sublayers?.contains { $0.name == "phase" } ?? false)
    }

    func testFailedSubmissionClearsTheCallbackAndCancellationFiresOnce() async {
        let button = BrandButton("Save") {}
        var events = [String]()
        XCTAssertEqual(button.phase, "")
        button.onSubmissionCanceled = { events.append("canceled:\(button.phase)") }
        button.submit({ XCTFail("Canceled press validated"); return true }) { XCTFail("Canceled press finished") }
        XCTAssertEqual(button.phase, "press")
        XCTAssertTrue(events.isEmpty)
        button.cancelSubmission()
        XCTAssertEqual(button.phase, "")
        XCTAssertNil(button.onSubmissionCanceled)
        button.cancelSubmission()
        XCTAssertEqual(events, ["canceled:"])
        let finished = expectation(description: "error hold finished")
        button.onSubmissionCanceled = { XCTFail("Validation failure was canceled") }
        button.submit({
            events.append(button.phase)
            DispatchQueue.main.async { events.append(button.phase) }
            return false
        }) {
            events.append(button.phase)
            finished.fulfill()
        }
        XCTAssertEqual(button.phase, "press")
        await fulfillment(of: [finished], timeout: 3)
        XCTAssertEqual(events, ["canceled:", "busy", "error", ""])
        XCTAssertNil(button.onSubmissionCanceled)
        XCTAssertFalse(button.componentLayer.sublayers?.contains { $0.name == "phase" } ?? false)
    }

    func testReverseTransitionSupersedesRemovalAndCompletion() async {
        let parent = BrandSurface(), list = BrandSurface(), edit = BrandSurface()
        parent.addSubview(list)
        parent.addSubview(edit)
        let finished = expectation(description: "latest pop")
        var completions = [String]()
        BrandTransition.push.run(from: list, to: edit)
        #if os(iOS)
        if !ComponentStyle.reduced { XCTAssertEqual(edit.layer.shadowOpacity, 0.3) }
        BrandTransition.control.run(from: edit, to: list) { completions.append("stale") }
        XCTAssertEqual(edit.layer.shadowOpacity, 0)
        #endif
        BrandTransition.pop.run(from: edit, to: list) { completions.append("stale") }
        BrandTransition.push.run(from: list, to: edit) { completions.append("stale") }
        BrandTransition.pop.run(from: edit, to: list) {
            completions.append("pop")
            edit.removeFromSuperview()
            finished.fulfill()
        }
        XCTAssertTrue(list.superview === parent)
        XCTAssertTrue(edit.superview === parent)
        XCTAssertTrue(completions.isEmpty)
        await fulfillment(of: [finished], timeout: 3)
        XCTAssertTrue(list.superview === parent)
        XCTAssertNil(edit.superview)
        XCTAssertEqual(completions, ["pop"])
        #if os(iOS)
        XCTAssertEqual(edit.layer.shadowOpacity, 0)
        #endif
    }

    #if os(macOS)
    func testOutsideClickResignsOnlyOnBackgroundAndInstallsOnce() throws {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200),
                              styleMask: .borderless, backing: .buffered, defer: false)
        let root = try XCTUnwrap(window.contentView)
        let field = NSTextView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        root.addSubview(field)
        BackgroundClick.install(on: root)
        BackgroundClick.install(on: root)
        let installed = root.gestureRecognizers.compactMap { $0 as? BackgroundClick }
        XCTAssertEqual(installed.count, 1)
        let click = try XCTUnwrap(installed.first)
        XCTAssertTrue(window.makeFirstResponder(field))
        for point in [CGPoint(x: -1, y: 0), CGPoint(x: 50, y: 50)] {
            click.dismiss(at: point)
            XCTAssertTrue(window.firstResponder === field)
        }
        click.dismiss(at: CGPoint(x: 150, y: 150))
        XCTAssertFalse(window.firstResponder === field)
    }

    func testScalingKeepsFrameAndReleaseOutsideDoesNotTap() throws {
        let card = BrandSurface()
        card.frame = CGRect(x: 0, y: 0, width: 100, height: 50)
        let layer = card.componentLayer
        let frame = layer.frame
        card.centerScaleAnchor()
        XCTAssertEqual(layer.anchorPoint, CGPoint(x: 0.5, y: 0.5))
        XCTAssertEqual(layer.frame, frame)
        var count = 0
        card.onPress = { count += 1 }
        for x in [99, 100] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: .leftMouseUp, location: CGPoint(x: x, y: 10),
                modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
            card.mouseUp(with: event)
            XCTAssertEqual(count, 1)
        }
    }
    #else
    func testInteractiveReturnRejectsZeroSizeAndIgnoresAnOlderCompletion() {
        let root = UIView(), front = UIView(), back = UIView()
        back.isHidden = true
        root.addSubview(front)
        let gesture = InteractiveReturn()
        var commits = 0
        gesture.install(in: root, behind: back, sheet: false) { commits += 1 }
        for size in [CGSize(width: 0, height: 1), CGSize(width: 1, height: 0)] {
            front.frame.size = size
            gesture.begin()
            XCTAssertNil(gesture.front)
            XCTAssertNil(back.superview)
        }
        front.frame.size = CGSize(width: 1, height: 1)
        gesture.begin()
        XCTAssertFalse(back.isHidden)
        gesture.complete(gesture.generation, finish: false)
        XCTAssertTrue(back.isHidden)
        XCTAssertNil(back.superview)
        XCTAssertEqual(commits, 0)
        gesture.begin()
        let old = gesture.generation
        gesture.begin()
        gesture.complete(old, finish: true)
        XCTAssertTrue(gesture.front === front)
        XCTAssertTrue(back.superview === root)
        XCTAssertFalse(back.isHidden)
        XCTAssertEqual(commits, 0)
        gesture.complete(gesture.generation, finish: true)
        XCTAssertEqual(commits, 1)
        gesture.begin()
        gesture.uninstall()
        gesture.complete(gesture.generation, finish: true)
        XCTAssertNil(gesture.front)
        XCTAssertNil(back.superview)
        XCTAssertEqual(back.transform, .identity)
        XCTAssertEqual(front.alpha, 1)
        XCTAssertEqual(commits, 1)
    }
    #endif

    func testChangingOnlyTheLabelGlyphKeepsTheCaptionAndItsConstraints() throws {
        let old = try options("Label", #","text":"Species","icon":"cat""#)
        let next = try options("Label", #","text":"Species","icon":"rabbit""#)
        let label = BrandTypography.label("Species", icon: "cat")
        let glyph = try XCTUnwrap(label.firstControl(BrandImage.self))
        let caption = try XCTUnwrap(label.firstControl(NativeLabel.self))
        XCTAssertTrue(old.accepts(next))
        XCTAssertTrue(label.applyBrandUpdate(next))
        XCTAssertTrue(label.firstControl(BrandImage.self) === glyph)
        XCTAssertTrue(label.firstControl(NativeLabel.self) === caption)
        XCTAssertEqual(glyph.resource, "rabbit")
        XCTAssertFalse(old.accepts(try options("Label", #","text":"Species","icon":"""#)))
        XCTAssertFalse(old.accepts(try options("Label", #","text":"Species""#)))
        XCTAssertFalse(old.accepts(try options("Label", #","text":"Name","icon":"rabbit""#)))
    }

    #if os(macOS)
    func testAnInsertedGridCellFitsBeforeJoiningTheRowConstraints() {
        let first = BrandSurface(), last = BrandSurface()
        let row = BrandGridRow(cells: [first], columns: 2, gap: 10)
        row.frame = CGRect(x: 0, y: 0, width: 210, height: 80)
        row.layoutSubtreeIfNeeded()
        XCTAssertNil(last.superview)
        row.stageInsertion {
            XCTAssertFalse(row.arrange([first, last, BrandSurface()]))
            XCTAssertTrue(row.arrange([first, last]))
        }
        XCTAssertTrue(last.superview === row)
        XCTAssertTrue(last.translatesAutoresizingMaskIntoConstraints)
        XCTAssertEqual(last.frame, CGRect(x: 110, y: 0, width: 100, height: 80))
        row.finishInsertion()
        row.finishInsertion()
        XCTAssertFalse(last.translatesAutoresizingMaskIntoConstraints)
        row.frame.size.width = 310
        row.layoutSubtreeIfNeeded()
        XCTAssertEqual(last.frame.width, 150)
        XCTAssertEqual(row.constraints.filter { $0.firstItem === last && $0.firstAttribute == .width }.count, 1)
        XCTAssertTrue(row.arrange([first]))
        XCTAssertNil(last.superview)
        row.stageInsertion { XCTAssertTrue(row.arrange([first, last])) }
        XCTAssertTrue(row.arrange([]))
        row.finishInsertion()
        XCTAssertNil(last.superview)
    }
    #endif

    func testSubtreeReusesOnlyTheCurrentValidTheme() {
        let old = NativeTheme.current
        defer {
            _ = installNativeTheme(nil)
            NativeTheme.current = old
        }
        let keys = ["canvas", "panel", "raised", "field", "ink", "secondary", "muted", "inverse",
                    "link", "line", "border", "error"]
        let colors = keys.map { #""\#($0)":{"r":0,"g":0,"b":0,"a":1}"# }.joined(separator: ",")
        let payload = """
        {"light":{\(colors)},"dark":{\(colors)},"interfaceFace":"First","displayFace":"Title",
        "bodySize":14,"displaySize":24,"fieldRadius":4,"cardRadius":4,"surfaceRadius":4,
        "inset":2,"gap":2,"padding":4,"raised":[],"floating":[],"overlay":[]}
        """
        XCTAssertTrue(ensureNativeTheme(payload))
        let key: NSString = "retained"
        ComponentStyle.fonts.setObject(ComponentStyle.font(), forKey: key)
        XCTAssertTrue(ensureNativeTheme(payload))
        XCTAssertNotNil(ComponentStyle.fonts.object(forKey: key))
        XCTAssertTrue(ensureNativeTheme(payload.replacingOccurrences(of: "First", with: "Second")))
        XCTAssertNil(ComponentStyle.fonts.object(forKey: key))
        XCTAssertEqual(NativeTheme.current?.interfaceFace, "Second")
        XCTAssertFalse(ensureNativeTheme("{}"))
        XCTAssertNil(NativeTheme.current)
        XCTAssertTrue(ensureNativeTheme(payload))
        XCTAssertEqual(NativeTheme.current?.interfaceFace, "First")
        XCTAssertTrue(ensureNativeTheme(nil))
        XCTAssertNil(NativeTheme.current)
    }
}
