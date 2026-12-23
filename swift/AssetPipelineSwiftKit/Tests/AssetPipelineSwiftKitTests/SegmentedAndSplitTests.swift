// SegmentedAndSplitTests — the layer-drawn segmented control (connected,
// survey row 17; gliding, row 55) and split button (row 16) of wave C6b:
// shapes at rest, pressed and selected; the motion each change adds; the
// callbacks; keys; accessibility; and the C entry points.

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

private var firedActions: [(UInt64, Double)] = []
private let recordingTrampoline: @convention(c) (UInt64, Double) -> Void = { token, value in
    firedActions.append((token, value))
}

private func keyEvent(_ key: NSEvent.SpecialKey?, characters: String? = nil) -> NSEvent {
    let text = characters ?? key.map { String(Character(UnicodeScalar($0.rawValue)!)) } ?? ""
    return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                            characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: 0)!
}

private func center(_ rect: CGRect) -> CGPoint { CGPoint(x: rect.midX, y: rect.midY) }

private let segmentKey = APSKShapeMorph.defaultKey
private let fillKey = APSKLayerColorFade.animationKey(for: "fillColor")

final class SegmentedAndSplitTests: XCTestCase {
    override func tearDown() {
        APSKEffectEnvironment.reduceMotionOverride = nil
        super.tearDown()
    }

    private func connected(selected: Int? = nil) -> APSKAppKitSegmentedControl {
        let control = APSKAppKitSegmentedControl(segments: ["Day", "Week", "Month"], selected: selected, style: .connected, accessibilityName: "Range")
        control.reducesMotion = { false }
        return control
    }

    private func gliding(selected: Int? = 0) -> APSKAppKitSegmentedControl {
        let control = APSKAppKitSegmentedControl(segments: ["Day", "Week", "Month"], selected: selected, style: .gliding, accessibilityName: "Range")
        control.reducesMotion = { false }
        return control
    }

    // MARK: - Connected

    func testConnectedSegmentsAreTheirTextWidePlusPaddingWithATwoPointGap() {
        let control = connected()
        XCTAssertEqual(control.segmentFrames.count, 3)
        for (index, title) in ["Day", "Week", "Month"].enumerated() {
            let frame = control.segmentFrames[index]
            XCTAssertEqual(frame.height, 32)
            XCTAssertEqual(frame.width, APSKShapeControlMetrics.textWidth(title) + 32)
            XCTAssertEqual(control.shapeLayers[index].frame, frame)
        }
        XCTAssertEqual(control.segmentFrames[1].minX - control.segmentFrames[0].maxX, 2)
        XCTAssertEqual(control.segmentFrames[2].minX - control.segmentFrames[1].maxX, 2)
        XCTAssertEqual(control.intrinsicContentSize, NSSize(width: control.segmentFrames[2].maxX, height: 32))
        XCTAssertNil(control.segmentIndex(at: CGPoint(x: control.segmentFrames[0].maxX + 1, y: 16)), "the gap belongs to no segment")
    }

    func testConnectedRestingShapesRoundTheOuterCornersAndEightTheInnerOnes() {
        let control = connected()
        XCTAssertEqual(control.shownRadii, [.sides(leading: 16, trailing: 8), .sides(leading: 8, trailing: 8), .sides(leading: 8, trailing: 16)])
        XCTAssertNil(control.shapeLayers[0].animationKeys(), "the mount draws without motion")
        XCTAssertEqual(control.shapeLayers[1].path, APSKShapeMorph.path(in: control.shapeLayers[1].bounds, radii: .uniform(8)))
    }

    func testConnectedSelectedSegmentIsItsOwnPillInTheAccent() {
        let control = connected(selected: 1)
        XCTAssertEqual(control.shownRadii[1], .uniform(16))
        let accent = APSKShapeControlPalette(appearance: control.effectiveAppearance).accent
        XCTAssertEqual(control.shapeLayers[1].fillColor, accent)
        XCTAssertNotEqual(control.shapeLayers[0].fillColor, accent)
        XCTAssertEqual(control.textLayers[1].foregroundColor, NSColor.white.cgColor)
    }

    func testConnectedPressTightensInnerCornersOnSpringInteractiveAndDarkensAtOnce() {
        let control = connected(selected: 2)
        let before = control.shapeLayers[1].fillColor
        control.pressBegan(at: center(control.segmentFrames[1]))
        XCTAssertEqual(control.pressedIndex, 1)
        XCTAssertEqual(control.shownRadii[1], .uniform(4))
        XCTAssertEqual(control.shapeLayers[1].path, APSKShapeMorph.path(in: control.shapeLayers[1].bounds, radii: .uniform(4)),
                       "the model path is already the pressed shape")
        assertSpring(control.shapeLayers[1].animation(forKey: segmentKey), is: AssetPipelineMotion.springInteractive)
        XCTAssertNotEqual(control.shapeLayers[1].fillColor, before)
        XCTAssertNil(control.shapeLayers[1].animation(forKey: fillKey), "the press darkening shows in the first frame")
        XCTAssertNil(control.shapeLayers[0].animation(forKey: segmentKey), "only the pressed segment moves")
    }

    func testConnectedReleaseOnTheSameSegmentSelectsItOnSpringSnappyAndFiresOnce() {
        let control = connected(selected: 0)
        var fired: [Int] = []
        control.onSelect = { fired.append($0) }
        let frameBefore = control.frame
        control.pressBegan(at: center(control.segmentFrames[2]))
        control.pressEnded(at: center(control.segmentFrames[2]))
        XCTAssertEqual(control.selectedIndex, 2)
        XCTAssertEqual(fired, [2])
        XCTAssertEqual(control.shownRadii[2], .uniform(16))
        XCTAssertEqual(control.shownRadii[0], .sides(leading: 16, trailing: 8))
        assertSpring(control.shapeLayers[2].animation(forKey: segmentKey), is: AssetPipelineMotion.springSnappy)
        assertSpring(control.shapeLayers[0].animation(forKey: segmentKey), is: AssetPipelineMotion.springSnappy)
        let fade = control.shapeLayers[2].animation(forKey: fillKey) as? CABasicAnimation
        XCTAssertEqual(fade?.duration ?? 0, AssetPipelineMotion.durationFast, accuracy: 0.0001)
        XCTAssertEqual(fade?.timingFunction, AssetPipelineMotion.easeOut.timingFunction)
        XCTAssertEqual(control.frame, frameBefore, "the control keeps its size")
    }

    func testClickingTheSelectedSegmentFiresNothing() {
        let control = connected(selected: 1)
        var fired: [Int] = []
        control.onSelect = { fired.append($0) }
        control.pressBegan(at: center(control.segmentFrames[1]))
        control.pressEnded(at: center(control.segmentFrames[1]))
        XCTAssertEqual(fired, [])
        XCTAssertEqual(control.shownRadii[1], .uniform(16))
    }

    func testReleaseOnAnotherSegmentDoesNotSelect() {
        let control = connected(selected: 0)
        var fired: [Int] = []
        control.onSelect = { fired.append($0) }
        control.pressBegan(at: center(control.segmentFrames[1]))
        control.pressEnded(at: center(control.segmentFrames[2]))
        XCTAssertEqual(control.selectedIndex, 0)
        XCTAssertNil(control.pressedIndex)
        XCTAssertEqual(fired, [])
        XCTAssertEqual(control.shownRadii[1], .sides(leading: 8, trailing: 8))
        assertSpring(control.shapeLayers[1].animation(forKey: segmentKey), is: AssetPipelineMotion.springSnappy)
    }

    func testConnectedSelectionUnderReduceMotionCrossFades() {
        let control = connected(selected: 0)
        control.reducesMotion = { true }
        control.select(1, notifies: false)
        XCTAssertEqual(control.shownRadii[1], .uniform(16))
        XCTAssertNil(control.shapeLayers[1].animation(forKey: segmentKey))
        XCTAssertEqual(control.shapeLayers[1].animation(forKey: kCATransition)?.duration ?? 0, 0.150, accuracy: 0.0001)
    }

    // MARK: - Gliding

    func testGlidingIndicatorIsPlacedBehindTheSelectionWithoutAnimation() throws {
        let control = gliding(selected: 1)
        let indicator = try XCTUnwrap(control.indicator)
        XCTAssertEqual(indicator.layer.frame, control.segmentFrames[1].insetBy(dx: 2, dy: 2))
        XCTAssertEqual(indicator.layer.cornerRadius, 14)
        XCTAssertEqual(indicator.layer.opacity, 1)
        XCTAssertNil(indicator.layer.animationKeys())
        XCTAssertEqual(control.segmentFrames[1].minX, control.segmentFrames[0].maxX, "gliding segments share the track")
        XCTAssertEqual(control.trackLayer?.cornerRadius, 16)
        let sublayers = try XCTUnwrap(control.layer?.sublayers)
        let indicatorPosition = try XCTUnwrap(sublayers.firstIndex(of: indicator.layer))
        let firstText = try XCTUnwrap(sublayers.firstIndex(of: control.textLayers[0]))
        XCTAssertLessThan(indicatorPosition, firstText, "the pill sits behind the text")
    }

    func testGlidingIndicatorGlidesToTheNewSelectionOnSpringSnappy() throws {
        let control = gliding(selected: 0)
        var fired: [Int] = []
        control.onSelect = { fired.append($0) }
        control.pressBegan(at: center(control.segmentFrames[2]))
        XCTAssertEqual(control.pressTintLayers[2].opacity, 1, "the press tint shows at once")
        control.pressEnded(at: center(control.segmentFrames[2]))
        let indicator = try XCTUnwrap(control.indicator)
        XCTAssertEqual(indicator.layer.frame, control.segmentFrames[2].insetBy(dx: 2, dy: 2))
        assertSpring(indicator.layer.animation(forKey: APSKGlidingIndicator.positionKey), is: AssetPipelineMotion.springSnappy)
        assertSpring(indicator.layer.animation(forKey: APSKGlidingIndicator.boundsKey), is: AssetPipelineMotion.springSnappy)
        XCTAssertEqual(control.pressTintLayers[2].opacity, 0)
        XCTAssertEqual(fired, [2])
        let fade = control.textLayers[2].animation(forKey: APSKLayerColorFade.animationKey(for: "foregroundColor")) as? CABasicAnimation
        XCTAssertEqual(fade?.duration ?? 0, AssetPipelineMotion.durationFast, accuracy: 0.0001)
    }

    func testGlidingUnderReduceMotionCrossFadesInOneHundredMilliseconds() throws {
        let control = gliding(selected: 0)
        control.reducesMotion = { true }
        control.select(2, notifies: false)
        let indicator = try XCTUnwrap(control.indicator)
        XCTAssertNil(indicator.layer.animationKeys())
        XCTAssertEqual(control.layer?.animation(forKey: kCATransition)?.duration ?? 0, 0.150, accuracy: 0.0001)
    }

    func testGlidingWithNoSelectionHidesThePill() throws {
        let control = gliding(selected: nil)
        XCTAssertEqual(try XCTUnwrap(control.indicator).layer.opacity, 0)
        control.select(1, notifies: false)
        XCTAssertEqual(try XCTUnwrap(control.indicator).layer.opacity, 1)
    }

    // MARK: - Keys and accessibility

    func testArrowKeysMoveTheSelectionAndFire() {
        let control = gliding(selected: 0)
        var fired: [Int] = []
        control.onSelect = { fired.append($0) }
        XCTAssertTrue(control.acceptsFirstResponder)
        control.keyDown(with: keyEvent(.rightArrow))
        control.keyDown(with: keyEvent(.rightArrow))
        control.keyDown(with: keyEvent(.rightArrow))
        control.keyDown(with: keyEvent(.leftArrow))
        XCTAssertEqual(fired, [1, 2, 1], "the selection stops at the last segment")
        XCTAssertEqual(control.selectedIndex, 1)
        XCTAssertEqual(control.focusRingMaskBounds, control.bounds)
    }

    func testSegmentsAreRadioButtonsInARadioGroup() {
        let control = connected(selected: 0)
        var fired: [Int] = []
        control.onSelect = { fired.append($0) }
        XCTAssertEqual(control.accessibilityRole(), .radioGroup)
        XCTAssertEqual(control.accessibilityLabel(), "Range")
        let elements = control.segmentAccessibilityElements
        XCTAssertEqual(control.accessibilityChildren()?.count, 3)
        XCTAssertEqual(elements.map { $0.accessibilityRole() }, [.radioButton, .radioButton, .radioButton])
        XCTAssertEqual(elements.map { $0.accessibilityLabel() }, ["Day", "Week", "Month"])
        XCTAssertEqual(elements.map { ($0.accessibilityValue() as? NSNumber)?.intValue }, [1, 0, 0])
        XCTAssertTrue(elements[2].accessibilityPerformPress())
        XCTAssertEqual(fired, [2])
        XCTAssertEqual(elements.map { ($0.accessibilityValue() as? NSNumber)?.intValue }, [0, 0, 1])
    }

    func testSegmentedEntryPointBuildsTheStyleAndFiresTheTokenWithTheIndex() {
        APSKRuntime._installTestTrampoline(recordingTrampoline)
        firedActions = []
        let titles: [UnsafeMutablePointer<CChar>] = ["One", "Two"].map { (text: String) in strdup(text)! }
        defer { titles.forEach { free($0) } }
        var pointers: [UnsafePointer<CChar>?] = titles.map { UnsafePointer<CChar>($0) }
        let raw = pointers.withUnsafeMutableBufferPointer { buffer in
            apskMakeAppKitSegmentedControl(UnsafePointer(buffer.baseAddress), 2, 0, 2, 77, "Pick")
        }
        let control = Unmanaged<APSKAppKitSegmentedControl>.fromOpaque(raw).takeRetainedValue()
        XCTAssertEqual(control.style, .gliding)
        XCTAssertEqual(control.segmentTitles, ["One", "Two"])
        XCTAssertEqual(control.selectedIndex, 0)
        control.pressBegan(at: center(control.segmentFrames[1]))
        control.pressEnded(at: center(control.segmentFrames[1]))
        XCTAssertEqual(firedActions.count, 1)
        XCTAssertEqual(firedActions.first?.0, 77)
        XCTAssertEqual(firedActions.first?.1, 1)
    }

    // MARK: - Split button

    private func split() -> APSKAppKitSplitButton {
        let button = APSKAppKitSplitButton(title: "Save", items: ["Save As…", "Export"], accessibilityName: nil)
        button.reducesMotion = { false }
        button.presentMenu = { _, _, _ in }
        return button
    }

    func testSplitHalvesAtRest() {
        let button = split()
        XCTAssertEqual(button.primaryFrame, CGRect(x: 0, y: 0, width: APSKShapeControlMetrics.textWidth("Save") + 32, height: 32))
        XCTAssertEqual(button.menuFrame.minX - button.primaryFrame.maxX, 2)
        XCTAssertEqual(button.menuFrame.size, CGSize(width: 32, height: 32))
        XCTAssertEqual(button.shownPrimaryRadii, .sides(leading: 16, trailing: 4))
        XCTAssertEqual(button.shownMenuRadii, .sides(leading: 4, trailing: 16))
        let palette = APSKShapeControlPalette(appearance: button.effectiveAppearance)
        XCTAssertEqual(button.primaryShape.fillColor, palette.accent)
        XCTAssertEqual(button.menuShape.fillColor, palette.accent)
        XCTAssertEqual(button.titleLayer.foregroundColor, NSColor.white.cgColor)
        XCTAssertNil(button.primaryShape.animationKeys())
    }

    func testSplitPrimaryPressGrowsTheInnerCornersAndReleaseFiresOnce() {
        let button = split()
        var primary = 0
        button.onPrimary = { primary += 1 }
        let accent = button.primaryShape.fillColor
        button.pressBegan(at: center(button.primaryFrame))
        XCTAssertEqual(button.shownPrimaryRadii, .sides(leading: 16, trailing: 8))
        assertSpring(button.primaryShape.animation(forKey: segmentKey), is: AssetPipelineMotion.springInteractive)
        XCTAssertNotEqual(button.primaryShape.fillColor, accent)
        XCTAssertNil(button.primaryShape.animation(forKey: fillKey), "the press darkening shows in the first frame")
        XCTAssertEqual(primary, 0)
        button.pressEnded(at: center(button.primaryFrame))
        XCTAssertEqual(primary, 1)
        XCTAssertEqual(button.shownPrimaryRadii, .sides(leading: 16, trailing: 4))
        assertSpring(button.primaryShape.animation(forKey: segmentKey), is: AssetPipelineMotion.springSnappy)
        XCTAssertEqual(button.primaryShape.fillColor, accent)
    }

    func testSplitMenuHoldsTheItemsInOrderAndEachFiresItsIndex() {
        let button = split()
        var chosen: [Int] = []
        button.onItem = { chosen.append($0) }
        XCTAssertEqual(button.itemMenu.items.map(\.title), ["Save As…", "Export"])
        button.itemChosen(button.itemMenu.items[1])
        button.itemChosen(button.itemMenu.items[0])
        XCTAssertEqual(chosen, [1, 0])
    }

    func testOpeningTheMenuMakesACircleAndTurnsTheChevronThenClosingRestoresThem() {
        let button = split()
        var presented: (NSMenu, NSPoint)?
        var deferred: [() -> Void] = []
        button.presentMenu = { menu, location, _ in presented = (menu, location) }
        button.nextTurn = { deferred.append($0) }
        let frameBefore = button.frame
        button.pressBegan(at: center(button.menuFrame))
        XCTAssertEqual(button.shownMenuRadii, .sides(leading: 8, trailing: 16))
        button.pressEnded(at: center(button.menuFrame))
        XCTAssertTrue(button.isMenuOpen)
        XCTAssertEqual(button.shownMenuRadii, .uniform(16), "the menu half is a circle")
        assertSpring(button.menuShape.animation(forKey: segmentKey), is: AssetPipelineMotion.springSnappy)
        let angle = (button.chevronLayer.value(forKeyPath: "transform.rotation.z") as? NSNumber)?.doubleValue ?? 0
        XCTAssertEqual(abs(angle), Double.pi, accuracy: 0.0001)
        assertSpring(button.chevronLayer.animation(forKey: APSKAppKitSplitButton.chevronKey), is: AssetPipelineMotion.springSnappy)
        XCTAssertNil(presented, "the menu waits for the next run-loop turn, after the open motion commits")
        XCTAssertEqual(deferred.count, 1)
        deferred.forEach { $0() }
        XCTAssertTrue(presented?.0 === button.itemMenu)
        XCTAssertEqual(presented?.1, NSPoint(x: button.menuFrame.minX, y: -4), "leading edges aligned, 4 points below")

        button.menuDidClose(button.itemMenu)
        XCTAssertFalse(button.isMenuOpen)
        XCTAssertEqual(button.shownMenuRadii, .sides(leading: 4, trailing: 16))
        let closed = (button.chevronLayer.value(forKeyPath: "transform.rotation.z") as? NSNumber)?.doubleValue ?? 1
        XCTAssertEqual(closed, 0, accuracy: 0.0001)
        assertSpring(button.chevronLayer.animation(forKey: APSKAppKitSplitButton.chevronKey), is: AssetPipelineMotion.springSnappy)
        XCTAssertEqual(button.frame, frameBefore, "the button keeps its size")
    }

    func testOpeningTheMenuUnderReduceMotionCrossFades() {
        let button = split()
        button.nextTurn = { _ in }
        button.reducesMotion = { true }
        button.openMenu()
        XCTAssertNil(button.menuShape.animation(forKey: segmentKey))
        XCTAssertNil(button.chevronLayer.animation(forKey: APSKAppKitSplitButton.chevronKey))
        XCTAssertEqual(button.menuShape.animation(forKey: kCATransition)?.duration ?? 0, 0.150, accuracy: 0.0001)
        XCTAssertEqual(button.chevronLayer.animation(forKey: kCATransition)?.duration ?? 0, 0.150, accuracy: 0.0001)
    }

    func testSplitKeysFireThePrimaryAndOpenTheMenu() {
        let button = split()
        button.nextTurn = { _ in }
        var primary = 0
        button.onPrimary = { primary += 1 }
        XCTAssertTrue(button.acceptsFirstResponder)
        button.keyDown(with: keyEvent(nil, characters: " "))
        button.keyDown(with: keyEvent(.carriageReturn))
        XCTAssertEqual(primary, 2)
        button.keyDown(with: keyEvent(.downArrow))
        XCTAssertTrue(button.isMenuOpen)
    }

    func testSplitAccessibilityHasAButtonAndAMenuButton() {
        let button = split()
        button.nextTurn = { _ in }
        var primary = 0
        button.onPrimary = { primary += 1 }
        XCTAssertEqual(button.accessibilityChildren()?.count, 2)
        XCTAssertEqual(button.primaryElement.accessibilityRole(), .button)
        XCTAssertEqual(button.primaryElement.accessibilityLabel(), "Save")
        XCTAssertEqual(button.menuElement.accessibilityRole(), .menuButton)
        XCTAssertEqual(button.menuElement.accessibilityLabel(), "More options for Save")
        XCTAssertTrue(button.primaryElement.accessibilityPerformPress())
        XCTAssertEqual(primary, 1)
        XCTAssertTrue(button.menuElement.accessibilityPerformPress())
        XCTAssertTrue(button.isMenuOpen)
    }

    func testSplitEntryPointFiresThePrimaryAndItemTokens() {
        APSKRuntime._installTestTrampoline(recordingTrampoline)
        firedActions = []
        let titles: [UnsafeMutablePointer<CChar>] = ["A", "B"].map { (text: String) in strdup(text)! }
        defer { titles.forEach { free($0) } }
        var pointers: [UnsafePointer<CChar>?] = titles.map { UnsafePointer<CChar>($0) }
        var tokens: [UInt64] = [11, 0]
        let raw = pointers.withUnsafeMutableBufferPointer { names in
            tokens.withUnsafeMutableBufferPointer { values in
                apskMakeAppKitSplitButton("Run", UnsafePointer(names.baseAddress), 2, UnsafePointer(values.baseAddress),
                                          nil, nil, 5, nil)
            }
        }
        let button = Unmanaged<APSKAppKitSplitButton>.fromOpaque(raw).takeRetainedValue()
        XCTAssertEqual(button.title, "Run")
        XCTAssertEqual(button.itemMenu.items.map(\.title), ["A", "B"])
        button.onPrimary()
        button.itemChosen(button.itemMenu.items[0])
        button.itemChosen(button.itemMenu.items[1])
        XCTAssertEqual(firedActions.map(\.0), [5, 11], "token 0 fires nothing")
        XCTAssertEqual(firedActions.map(\.1), [0, 0])
        XCTAssertTrue(button.itemMenu.items.allSatisfy { $0.image == nil }, "NULL symbols draw no image")
    }

    func testSplitMenuShowsItemSymbolsAndDrawsDestructiveItemsInRed() {
        let names: [UnsafeMutablePointer<CChar>] = ["Duplicate", "Delete", "Rename"].map { (text: String) in strdup(text)! }
        let symbolNames: [UnsafeMutablePointer<CChar>] = ["plus.square.on.square", "trash", ""].map { (text: String) in strdup(text)! }
        defer { (names + symbolNames).forEach { free($0) } }
        var titlePointers: [UnsafePointer<CChar>?] = names.map { UnsafePointer<CChar>($0) }
        var symbolPointers: [UnsafePointer<CChar>?] = symbolNames.map { UnsafePointer<CChar>($0) }
        var destructive: [Int32] = [0, 1, 0]
        let raw = titlePointers.withUnsafeMutableBufferPointer { titles in
            symbolPointers.withUnsafeMutableBufferPointer { symbols in
                destructive.withUnsafeMutableBufferPointer { flags in
                    apskMakeAppKitSplitButton("Edit", UnsafePointer(titles.baseAddress), 3, nil,
                                              UnsafePointer(symbols.baseAddress), UnsafePointer(flags.baseAddress), 0, nil)
                }
            }
        }
        let button = Unmanaged<APSKAppKitSplitButton>.fromOpaque(raw).takeRetainedValue()
        let items = button.itemMenu.items
        XCTAssertEqual(items.map(\.title), ["Duplicate", "Delete", "Rename"])
        XCTAssertNotNil(items[0].image, "an item's SF Symbol shows in the menu")
        XCTAssertNotNil(items[1].image)
        XCTAssertNil(items[2].image, "an empty symbol name is no symbol")
        XCTAssertNil(items[0].attributedTitle, "a plain item keeps the menu's own title")
        let red = items[1].attributedTitle?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        XCTAssertEqual(red, NSColor.systemRed, "a destructive item reads in the system red")
        XCTAssertEqual(button.itemIsDestructive, [false, true, false])
    }
}
#endif
