import XCTest
@testable import AssetPipelineSwiftKit
#if os(macOS)
import AppKit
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

    func testThemeInstallFlushesBoundedCachesAndReplacesCanvas() {
        let old = NativeTheme.current
        defer { NativeTheme.current = old }
        XCTAssertEqual(ComponentStyle.fonts.countLimit, 128)
        XCTAssertEqual(ComponentStyle.colors.countLimit, 96)
        XCTAssertEqual(ComponentStyle.faces.countLimit, 12)
        let paint = NativeTheme.Paint(r: 0, g: 0, b: 0, a: 1)
        let palette = NativeTheme.Palette(canvas: paint, panel: paint, raised: paint, field: paint,
            ink: paint, secondary: paint, muted: paint, inverse: paint, link: paint, line: paint,
            border: paint, error: paint, focus: nil, primary: nil, pressed: nil, selection: nil)
        NativeTheme.current = NativeTheme(light: palette, dark: palette, componentPalette: ["test": ["000000","ffffff"]],
            durations: nil, steps: nil, interfaceFace: "", displayFace: "", bodySize: 14, displaySize: 24,
            fieldRadius: 10, cardRadius: 14, surfaceRadius: 16, inset: 16, gap: 8, padding: 12,
            raised: [], floating: [], overlay: [])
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

    func testEditorLimitsAndSingleLineWriteback() throws {
        for limit in [-1, 65536] {
            XCTAssertThrowsError(try options("TextField", ",\"limit\":\(limit)")) { error in
                XCTAssertTrue(error is DecodingError)
            }
        }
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

    func testGridColumnFastPathsAndOverflowToAnotherRow() {
        for count in [0, 1, 2, 16, 17] {
            let cell = BrandSurface()
            let grid = BrandLayout.grid([cell], columns: count, horizontal: 1, vertical: 2)
            XCTAssertEqual(grid is BrandGridRow, count == 2 || count == 16)
            XCTAssertEqual(grid is NativeStack, count == 1 || count == 17)
            XCTAssertEqual(cell.superview == nil, count == 0)
            if let row = grid as? BrandGridRow {
                XCTAssertTrue(row.arrange((0..<count).map { _ in BrandSurface() }))
                XCTAssertNil(cell.superview)
                XCTAssertFalse(row.arrange((0...count).map { _ in BrandSurface() }))
            }
        }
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
        // The completion runs with the success face showing, and the face
        // resets as it returns when no transition carries the page away.
        XCTAssertEqual(events, ["busy", "success"])
        XCTAssertEqual(button.phase, "")
        XCTAssertFalse(button.componentLayer.sublayers?.contains { $0.name == "phase" } ?? false)
    }

    func testDepartingPageKeepsItsSuccessFaceUntilTheTransitionEnds() async {
        let parent = BrandSurface()
        let old = BrandSurface()
        let next = BrandSurface()
        let button = BrandButton("Sign in", role: "primary") {}
        for page in [old, next] { parent.addSubview(page) }
        old.addSubview(button)
        var faces = [String]()
        let finished = expectation(description: "transition")
        button.submit({ true }) {
            BrandTransition.reveal.run(from: old, to: next) {
                faces.append(button.phase)
                old.removeFromSuperview()
                finished.fulfill()
            }
            faces.append(button.phase)
        }
        await fulfillment(of: [finished], timeout: 5)
        XCTAssertEqual(faces, ["success", "success"])
        XCTAssertEqual(button.phase, "")
        XCTAssertFalse(button.holdsFace)
        XCTAssertNil(old.componentLayer.animation(forKey: BrandTransition.departureOpacity))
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
        let old = gesture.generation
        gesture.begin()
        gesture.complete(old, finish: true)
        XCTAssertTrue(gesture.front === front)
        XCTAssertTrue(back.superview === root)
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
