// ToastStackSlotTests — a parked toast gives its stack slot back exactly as
// it was before the toast came in: its size along the stack's orientation
// and its share of the stack's spacing (review cd299737, MAJOR 1).
// Window-free: the stacks are laid out by hand, and the toast is parked and
// unparked directly (its exit needs a window; OverlaysTests drives the full
// exit in a window).

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

final class ToastStackSlotTests: XCTestCase {
    /// Where the toast sits among its neighbors.
    private enum Slot { case middle, last }

    private struct Layout: Equatable {
        let stackSize: NSSize
        let neighborFrames: [NSRect]
    }

    /// A toast presented before it has a window, as the lane makes it: it
    /// waits, visible and clear, to come in.
    private func makePresentedToast() -> APSKAppKitToastView {
        let toast = APSKAppKitToastView(message: "Saved", actionLabel: "Undo", closeLabel: "Close",
                                        dismissAfter: 0, pausesOnHover: false,
                                        closeToken: 0, actionToken: 0, dismissToken: 0)
        toast.reduceMotionOverride = true
        toast.voiceOverOverride = false
        toast.present()
        return toast
    }

    /// Two labels arranged the way the renderer adds children.
    private func makeStack(_ orientation: NSUserInterfaceLayoutOrientation) -> (NSStackView, [NSView]) {
        let neighbors: [NSView] = [NSTextField(labelWithString: "Above"), NSTextField(labelWithString: "Below")]
        let stack = NSStackView()
        neighbors.forEach(stack.addArrangedSubview)
        stack.orientation = orientation
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsetsZero
        return (stack, neighbors)
    }

    /// Adds the toast at `slot`: between the labels, or after them.
    private func arrange(_ toast: NSView, in stack: NSStackView, at slot: Slot) {
        switch slot {
        case .middle: stack.insertArrangedSubview(toast, at: 1)
        case .last: stack.addArrangedSubview(toast)
        }
    }

    /// Sizes the stack to its content and lays it out, then reads it.
    private func layOut(_ stack: NSStackView, _ neighbors: [NSView]) -> Layout {
        stack.setFrameSize(stack.fittingSize)
        stack.layoutSubtreeIfNeeded()
        return Layout(stackSize: stack.frame.size, neighborFrames: neighbors.map(\.frame))
    }

    private func checkParkedToastGivesItsSlotBack(_ orientation: NSUserInterfaceLayoutOrientation, _ slot: Slot,
                                                  file: StaticString = #filePath, line: UInt = #line) {
        let (stack, neighbors) = makeStack(orientation)
        let before = layOut(stack, neighbors)

        let toast = makePresentedToast()
        arrange(toast, in: stack, at: slot)
        let presented = layOut(stack, neighbors)
        XCTAssertNotEqual(presented, before, "the presented toast takes a slot", file: file, line: line)

        toast.park()
        XCTAssertTrue(stack.arrangedSubviews.contains(toast), file: file, line: line)
        XCTAssertFalse(toast.isHidden, file: file, line: line)
        let parked = layOut(stack, neighbors)
        print("ToastStackSlot \(orientation == .vertical ? "vertical" : "horizontal") \(slot):",
              "before \(before.neighborFrames) presented \(presented.neighborFrames) parked \(parked.neighborFrames)")
        XCTAssertEqual(parked, before, "the parked toast leaves no gap", file: file, line: line)

        toast.unpark()
        XCTAssertEqual(layOut(stack, neighbors), presented, "unparking restores the slot", file: file, line: line)
        stack.arrangedSubviews.forEach {
            XCTAssertEqual(stack.customSpacing(after: $0), NSStackView.useDefaultSpacing,
                           "the spacing is restored", file: file, line: line)
        }
    }

    func testVerticalStackMiddleToast() { checkParkedToastGivesItsSlotBack(.vertical, .middle) }
    func testVerticalStackLastToast() { checkParkedToastGivesItsSlotBack(.vertical, .last) }
    func testHorizontalStackMiddleToast() { checkParkedToastGivesItsSlotBack(.horizontal, .middle) }
    func testHorizontalStackLastToast() { checkParkedToastGivesItsSlotBack(.horizontal, .last) }

    /// A custom spacing the host set keeps its value across a park.
    func testParkRestoresAHostsCustomSpacing() {
        let (stack, neighbors) = makeStack(.vertical)
        stack.setCustomSpacing(20, after: neighbors[1])
        let before = layOut(stack, neighbors)
        let toast = makePresentedToast()
        arrange(toast, in: stack, at: .last)
        _ = layOut(stack, neighbors)
        toast.park()
        XCTAssertEqual(stack.customSpacing(after: neighbors[1]), 0)
        XCTAssertEqual(layOut(stack, neighbors).neighborFrames, before.neighborFrames)
        toast.unpark()
        XCTAssertEqual(stack.customSpacing(after: neighbors[1]), 20)
    }

    // MARK: Two toasts in one stack (review f3b3da33, MAJOR 1)

    /// Where two toasts sit among the two labels.
    private enum Pair: String { case trailing, middle, middleAndTrailing }

    /// Adds two toasts at `pair`, with `insertArrangedSubview` for a middle
    /// slot and `addArrangedSubview` for a trailing one.
    private func arrange(_ toasts: [NSView], in stack: NSStackView, as pair: Pair) {
        switch pair {
        case .trailing:
            toasts.forEach(stack.addArrangedSubview)
        case .middle:
            stack.insertArrangedSubview(toasts[0], at: 1)
            stack.insertArrangedSubview(toasts[1], at: 2)
        case .middleAndTrailing:
            stack.insertArrangedSubview(toasts[0], at: 1)
            stack.addArrangedSubview(toasts[1])
        }
    }

    /// The custom spacing after every arranged view.
    private func spacings(_ stack: NSStackView) -> [CGFloat] {
        stack.arrangedSubviews.map { stack.customSpacing(after: $0) }
    }

    private func describe(_ values: [CGFloat]) -> [String] {
        values.map { $0 == NSStackView.useDefaultSpacing ? "default" : "\($0)" }
    }

    private func checkTwoParkedToastsGiveTheirSlotsBack(
        _ orientation: NSUserInterfaceLayoutOrientation, _ pair: Pair, parkOrder: [Int], unparkOrder: [Int],
        hostSpacingAfterBelow: CGFloat? = nil, file: StaticString = #filePath, line: UInt = #line
    ) {
        let (stack, neighbors) = makeStack(orientation)
        if let hostSpacingAfterBelow { stack.setCustomSpacing(hostSpacingAfterBelow, after: neighbors[1]) }
        let before = layOut(stack, neighbors)

        let toasts = [makePresentedToast(), makePresentedToast()]
        arrange(toasts, in: stack, as: pair)
        let hostSpacings = spacings(stack)
        let presented = layOut(stack, neighbors)
        XCTAssertNotEqual(presented, before, "the presented toasts take their slots", file: file, line: line)

        parkOrder.forEach { toasts[$0].park() }
        let parked = layOut(stack, neighbors)
        let name = "\(orientation == .vertical ? "vertical" : "horizontal") \(pair.rawValue) park \(parkOrder)"
            + " unpark \(unparkOrder)"
        print("ToastStackSlot two \(name): before size \(before.stackSize) frames \(before.neighborFrames)",
              "| parked size \(parked.stackSize) frames \(parked.neighborFrames)")
        XCTAssertEqual(parked, before, "the parked toasts leave no gap (\(name))", file: file, line: line)

        unparkOrder.forEach { toasts[$0].unpark() }
        let unparked = spacings(stack)
        print("ToastStackSlot two \(name): host spacings \(describe(hostSpacings))",
              "after unpark \(describe(unparked))")
        XCTAssertEqual(unparked, hostSpacings, "every spacing is the host's again (\(name))", file: file, line: line)
        XCTAssertEqual(layOut(stack, neighbors), presented, "unparking restores both slots (\(name))",
                       file: file, line: line)
    }

    private func checkEveryOrder(_ pair: Pair, file: StaticString = #filePath, line: UInt = #line) {
        for orientation in [NSUserInterfaceLayoutOrientation.vertical, .horizontal] {
            for parkOrder in [[0, 1], [1, 0]] {
                for unparkOrder in [[0, 1], [1, 0]] {
                    checkTwoParkedToastsGiveTheirSlotsBack(orientation, pair, parkOrder: parkOrder,
                                                           unparkOrder: unparkOrder, file: file, line: line)
                }
            }
        }
    }

    func testTwoTrailingToasts() { checkEveryOrder(.trailing) }
    func testTwoMiddleToasts() { checkEveryOrder(.middle) }
    func testOneMiddleAndOneTrailingToast() { checkEveryOrder(.middleAndTrailing) }

    /// A host's custom spacing after the last label comes back once both
    /// trailing toasts unpark, in either order.
    func testTwoTrailingToastsRestoreAHostsCustomSpacing() {
        for parkOrder in [[0, 1], [1, 0]] {
            for unparkOrder in [[0, 1], [1, 0]] {
                checkTwoParkedToastsGiveTheirSlotsBack(.vertical, .trailing, parkOrder: parkOrder,
                                                       unparkOrder: unparkOrder, hostSpacingAfterBelow: 20)
            }
        }
    }

    /// One toast comes back and leaves again while the other stays parked:
    /// the stack is still as it was before both came in.
    func testToastParksAgainWhileTheOtherStaysParked() {
        let (stack, neighbors) = makeStack(.vertical)
        let before = layOut(stack, neighbors)
        let toasts = [makePresentedToast(), makePresentedToast()]
        arrange(toasts, in: stack, as: .trailing)
        let hostSpacings = spacings(stack)
        toasts[0].park()
        toasts[1].park()
        toasts[0].unpark()
        XCTAssertEqual(stack.customSpacing(after: toasts[0]), 0, "the live toast is last before a parked one")
        toasts[0].park()
        XCTAssertEqual(layOut(stack, neighbors), before)
        toasts[1].unpark()
        toasts[0].unpark()
        XCTAssertEqual(spacings(stack), hostSpacings)
    }

    // MARK: The renderer's size pins (review f3b3da33, MINOR 3)

    /// A Snackbar with `maximum_width` 400 carries the renderer's width pin
    /// (`objc_constrain_width`, an equality at 999). Parked, it gives back
    /// the stack's fitting width; unparked, it has its pin again.
    func testParkedToastWithAWidthPinGivesBackTheStacksWidth() {
        checkPinnedToast(.vertical) { $0.widthAnchor.constraint(equalToConstant: 400) }
    }

    /// The same across a horizontal stack, with `minimum_height` 120
    /// (`objc_constrain_height`).
    func testParkedToastWithAHeightPinGivesBackTheStacksHeight() {
        checkPinnedToast(.horizontal) { $0.heightAnchor.constraint(equalToConstant: 120) }
    }

    private func checkPinnedToast(_ orientation: NSUserInterfaceLayoutOrientation,
                                  file: StaticString = #filePath, line: UInt = #line,
                                  pin makePin: (NSView) -> NSLayoutConstraint) {
        let (stack, neighbors) = makeStack(orientation)
        let before = layOut(stack, neighbors)
        let toast = makePresentedToast()
        let pin = makePin(toast)
        pin.priority = NSLayoutConstraint.Priority(999)
        pin.isActive = true
        arrange(toast, in: stack, at: .last)
        let presented = layOut(stack, neighbors)
        toast.park()
        let parked = layOut(stack, neighbors)
        print("ToastStackSlot pinned \(orientation == .vertical ? "vertical" : "horizontal"):",
              "before size \(before.stackSize) presented size \(presented.stackSize)",
              "parked size \(parked.stackSize) toast \(toast.frame)")
        XCTAssertEqual(parked, before, "the parked toast's pin no longer sizes the stack", file: file, line: line)
        XCTAssertFalse(stack.hasAmbiguousLayout, file: file, line: line)
        toast.unpark()
        XCTAssertTrue(pin.isActive, "unparking gives the pin back", file: file, line: line)
        XCTAssertEqual(layOut(stack, neighbors), presented, file: file, line: line)
    }

    /// The AppKit fact behind the fix: a stack keeps its spacing on both
    /// sides of a zero-height arranged view, so the gap between its
    /// neighbors doubles; with the spacing after it set to 0 the gap matches
    /// a hidden (detached) view.
    func testZeroSizeArrangedViewKeepsSpacingUnlessItsSpacingIsZero() {
        func box(_ height: CGFloat) -> NSView {
            let view = NSView()
            view.translatesAutoresizingMaskIntoConstraints = false
            view.heightAnchor.constraint(equalToConstant: height).isActive = true
            view.widthAnchor.constraint(equalToConstant: 100).isActive = true
            return view
        }
        func gap(_ configure: (NSStackView, NSView) -> Void) -> CGFloat {
            let above = box(20), middle = NSView(), below = box(20)
            middle.translatesAutoresizingMaskIntoConstraints = false
            let stack = NSStackView(views: [above, middle, below])
            stack.orientation = .vertical
            stack.spacing = 8
            stack.alignment = .leading
            stack.edgeInsets = NSEdgeInsetsZero
            configure(stack, middle)
            stack.setFrameSize(stack.fittingSize)
            stack.layoutSubtreeIfNeeded()
            return abs(above.frame.minY - below.frame.maxY)
        }
        let hidden = gap { _, middle in middle.isHidden = true }
        let zeroHeight = gap { _, middle in middle.heightAnchor.constraint(equalToConstant: 0).isActive = true }
        let zeroHeightNoSpacing = gap { stack, middle in
            middle.heightAnchor.constraint(equalToConstant: 0).isActive = true
            stack.setCustomSpacing(0, after: middle)
        }
        XCTAssertEqual(hidden, 8)
        XCTAssertEqual(zeroHeight, 16)
        XCTAssertEqual(zeroHeightNoSpacing, hidden)
    }

    /// A toast in no window collapses its slot at once, even with a press in
    /// the last frame: no click can wait on it.
    func testWindowFreeParkCollapsesAtOnce() {
        let toast = APSKAppKitToastView(message: "Saved", actionLabel: nil, closeLabel: "Close",
                                        dismissAfter: 0, pausesOnHover: false,
                                        closeToken: 11, actionToken: 12, dismissToken: 13)
        toast.lastInputAgeOverride = { 0 }
        let stack = NSStackView(views: [NSTextField(labelWithString: "Above"), toast])
        stack.orientation = .vertical
        toast.park()
        XCTAssertTrue(toast.isSlotCollapsed)
        toast.unpark()
        XCTAssertFalse(toast.isSlotCollapsed)
    }
}
#endif
