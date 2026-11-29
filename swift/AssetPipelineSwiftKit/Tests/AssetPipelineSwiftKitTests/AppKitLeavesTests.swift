// AppKitLeavesTests — the plain AppKit leaf controls of phase 3 of the
// view-layer plan (Sources/.../AppKitLeaves/): which backing each override
// gets, and that each control looks and behaves as its SwiftUI facade did.

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

private func pumpMainRunloop(_ seconds: TimeInterval) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    }
}

private func isHosting(_ view: NSView) -> Bool {
    String(describing: type(of: view)).contains("HostingView")
}

final class AppKitLeavesTests: XCTestCase {

    // MARK: - Label

    func testPlainLabelIsAnAppKitTextFieldAndTakesNewText() {
        let (field, state) = APSKAppKitLabel.make(text: "Hello", overrides: LabelOverrides())
        XCTAssertEqual(field.stringValue, "Hello")
        state.apskSetText("Goodbye")
        XCTAssertEqual(field.stringValue, "Goodbye")
    }

    func testLabelWithPaddingOrBackgroundKeepsSwiftUI() {
        let padded = LabelOverrides()
        padded.paddingTop = 4
        XCTAssertFalse(APSKAppKitLabel.supports(padded))
        let filled = LabelOverrides()
        filled.backgroundColor = .red
        XCTAssertFalse(APSKAppKitLabel.supports(filled))
        XCTAssertTrue(APSKAppKitLabel.supports(LabelOverrides()))
    }

    func testLabelRolesAndWeightMapToAppKit() {
        let overrides = LabelOverrides()
        overrides.labelRole = "secondary"
        overrides.fontWeight = 3
        overrides.fontSize = 20
        let (field, _) = APSKAppKitLabel.make(text: "Title", overrides: overrides)
        XCTAssertEqual(field.textColor, .secondaryLabelColor)
        XCTAssertEqual(field.font?.pointSize, 20)
    }

    func testStruckThroughLabelKeepsItsAlignmentAndLineBreakAfterNewText() {
        let overrides = LabelOverrides()
        overrides.strikethrough = 1
        overrides.textAlignment = "center"
        overrides.numberOfLines = 1
        let (field, state) = APSKAppKitLabel.make(text: "Milk", overrides: overrides)
        state.apskSetText("Bread")
        let text = field.attributedStringValue
        XCTAssertEqual(text.string, "Bread")
        let paragraph = text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertEqual(paragraph?.alignment, .center)
        XCTAssertEqual(paragraph?.lineBreakMode, .byTruncatingTail)
        XCTAssertNotNil(text.attribute(.strikethroughStyle, at: 0, effectiveRange: nil))
    }

    func testHiddenLabelKeepsItsSpaceAsSwiftUIDoes() {
        let overrides = LabelOverrides()
        overrides.hidden = 1
        let (field, _) = APSKAppKitLabel.make(text: "Hidden", overrides: overrides)
        XCTAssertFalse(field.isHidden)
        XCTAssertEqual(field.alphaValue, 0)
        XCTAssertFalse(field.isAccessibilityElement())
    }

    func testLongLabelWrapsAndGrowsTallerInANarrowColumn() {
        let text = String(repeating: "A label long enough to wrap in a narrow column. ", count: 4)
        let (field, _) = APSKAppKitLabel.make(text: text, overrides: LabelOverrides())
        let column = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 400))
        column.addSubview(field)
        column.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            column.widthAnchor.constraint(equalToConstant: 200),
            field.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            field.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            field.topAnchor.constraint(equalTo: column.topAnchor),
        ])
        column.layoutSubtreeIfNeeded()
        column.layoutSubtreeIfNeeded()
        let oneLine = NSFont.systemFont(ofSize: NSFont.systemFontSize).boundingRectForFont.height
        XCTAssertLessThanOrEqual(field.alignmentRect(forFrame: field.frame).width, 200)
        XCTAssertGreaterThan(field.frame.height, oneLine * 2)
    }

    func testOnlyAppKitControlsCountAsLeaves() {
        let (field, _) = APSKAppKitLabel.make(text: "Leaf", overrides: LabelOverrides())
        XCTAssertEqual(apskViewIsAppKitLeaf(Unmanaged.passUnretained(field).toOpaque()), 1)
        let padded = LabelOverrides()
        padded.paddingTop = 4
        var state: UnsafeMutableRawPointer? = nil
        let pointer = "Hosted".withCString { apskMakeAppKitLabel($0, Unmanaged.passUnretained(padded).toOpaque(), &state) }
        let hosted = Unmanaged<NSView>.fromOpaque(pointer).takeRetainedValue()
        XCTAssertEqual(apskViewIsAppKitLeaf(Unmanaged.passUnretained(hosted).toOpaque()), 0)
        if let state { Unmanaged<AnyObject>.fromOpaque(state).release() }
    }

    // MARK: - Button

    func testCachedButtonSizeMatchesAppKit() {
        for title in ["Edit 1", "Save draft", "W", "Edit 39", "A much longer button title"] {
            let (view, _) = APSKAppKitButtonFactory.make(label: title, overrides: ButtonOverrides(), actionToken: 0)
            let stock = NSButton(frame: .zero)
            stock.bezelStyle = .push
            stock.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
            stock.title = title
            XCTAssertEqual(view.button.intrinsicContentSize, stock.intrinsicContentSize, "title \(title)")
            XCTAssertEqual(view.intrinsicContentSize, stock.intrinsicContentSize, "title \(title)")
        }
    }

    func testProminentDestructiveOrColoredButtonsKeepSwiftUI() {
        let prominent = ButtonOverrides()
        prominent.style = "prominent"
        XCTAssertFalse(APSKAppKitButtonFactory.supports(prominent))
        let destructive = ButtonOverrides()
        destructive.role = "destructive"
        XCTAssertFalse(APSKAppKitButtonFactory.supports(destructive))
        let colored = ButtonOverrides()
        colored.backgroundColor = .blue
        XCTAssertFalse(APSKAppKitButtonFactory.supports(colored))
        let borderless = ButtonOverrides()
        borderless.style = "borderless"
        XCTAssertTrue(APSKAppKitButtonFactory.supports(borderless))
    }

    func testButtonSettersRetitleAndDisable() {
        let (view, state) = APSKAppKitButtonFactory.make(label: "Save", overrides: ButtonOverrides(), actionToken: 0)
        state.apskSetLabel("Saved")
        XCTAssertEqual(view.button.title, "Saved")
        state.apskSetDisabled(true)
        XCTAssertFalse(view.button.isEnabled)
        state.apskSetDisabled(false)
        XCTAssertTrue(view.button.isEnabled)
    }

    func testBusyCoversTheTitleKeepsTheSizeAndDisables() {
        let (view, state) = APSKAppKitButtonFactory.make(label: "Save draft", overrides: ButtonOverrides(), actionToken: 0)
        let size = view.intrinsicContentSize
        state.actionPhase.runsActions = true
        XCTAssertTrue(state.actionPhase.begin())
        pumpMainRunloop(0.15)
        XCTAssertEqual(state.actionPhase.phase, .busy)
        XCTAssertEqual(view.button.title, "")
        XCTAssertFalse(view.button.isEnabled)
        XCTAssertEqual(view.intrinsicContentSize, size)
        XCTAssertEqual(view.button.accessibilityLabel(), "Save draft, busy")
    }

    func testErrorBringsTheTitleBackAndShowsTheMessageUnderTheButton() {
        let (view, state) = APSKAppKitButtonFactory.make(label: "Save draft", overrides: ButtonOverrides(), actionToken: 0)
        let size = view.intrinsicContentSize
        state.actionPhase.runsActions = true
        XCTAssertTrue(state.actionPhase.begin())
        state.actionPhase.finish(.failure, message: "Could not save")
        XCTAssertEqual(view.button.title, "Save draft")
        XCTAssertTrue(view.button.isEnabled)
        XCTAssertFalse(view.look.errorLine.isHidden)
        XCTAssertEqual(view.look.errorLine.text, "Could not save")
        XCTAssertGreaterThan(view.intrinsicContentSize.height, size.height)
    }

    // MARK: - Toggle

    func testDefaultToggleIsAnAppKitSwitchAndTakesValues() {
        let (view, state) = APSKAppKitToggleFactory.make(label: "On", isOn: true, overrides: ToggleOverrides(), actionToken: 0)
        let control = view.control as? NSSwitch
        XCTAssertNotNil(control)
        XCTAssertEqual(control?.state, .on)
        state.apskSetValueProgrammatically(false)
        XCTAssertEqual(control?.state, .off)
    }

    func testCheckboxStyleIsAnAppKitCheckbox() {
        let overrides = ToggleOverrides()
        overrides.toggleStyle = "checkbox"
        let (view, _) = APSKAppKitToggleFactory.make(label: "Remember", isOn: false, overrides: overrides, actionToken: 0)
        XCTAssertFalse(view.control is NSSwitch)
        XCTAssertTrue(view.control is NSButton)
    }

    func testToggleWithAButtonStyleOrTintKeepsSwiftUI() {
        let button = ToggleOverrides()
        button.toggleStyle = "button"
        XCTAssertFalse(APSKAppKitToggleFactory.supports(button))
        let tinted = ToggleOverrides()
        tinted.foregroundColor = .green
        XCTAssertFalse(APSKAppKitToggleFactory.supports(tinted))
    }

    func testAFlipWhileBusyIsPutBack() {
        let (view, state) = APSKAppKitToggleFactory.make(label: "Sync", isOn: false, overrides: ToggleOverrides(), actionToken: 0)
        let control = view.control as! NSSwitch
        state.actionPhase.runsActions = true
        control.state = .on
        view.flipped(control)
        XCTAssertEqual(state.actionPhase.phase, .pending)
        control.state = .off
        view.flipped(control)
        XCTAssertEqual(control.state, .on)
    }

    func testMakeEntryPointsFallBackToTheSwiftUIFacade() {
        let overrides = ButtonOverrides()
        overrides.style = "prominent"
        var state: UnsafeMutableRawPointer? = nil
        let pointer = "Go".withCString { apskMakeAppKitButton($0, Unmanaged.passUnretained(overrides).toOpaque(), 0, &state) }
        let view = Unmanaged<NSView>.fromOpaque(pointer).takeRetainedValue()
        XCTAssertTrue(isHosting(view))
        if let state { Unmanaged<AnyObject>.fromOpaque(state).release() }
    }
}
#endif
